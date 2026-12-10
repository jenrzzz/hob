# Transcriptions (TRANSCRIPTIONS.md): a surface hands over audio, a GPU
# worker leases it and writes it down, and what a kind of audio is for
# happens after (a newscast becomes a note). hob is the passive side, as KAT
# is: it holds the queue and never reaches out to the worker, which is
# offline whenever its machine is busy with something else.
#
#   Transcriptions.submit!(io:, filename:, media_type:, kind:, ref:, ...)  → [row, created?]
#   Transcriptions.queues                                                  → { "transcription" => { pending:, leased: } }
#   Transcriptions.lease!(count)                                           → [rows, each with a fresh lease_token]
#   Transcriptions.complete!(row, token, status:, text:, ...)              → row
#   Transcriptions.release!(row, token)                                    → row
#
# Everything runs at the caller's clearance: a worker whose key is cleared
# personal never sees, leases, or hears of an intimate recording.
module Transcriptions
  class Invalid < StandardError; end
  class Stale < StandardError; end   # the lease ended, was reclaimed, or is someone else's

  MAX_BYTES = 100 * 1024 * 1024
  MAX_TEXT_BYTES = 5 * 1024 * 1024
  MAX_LEASE = 20
  RESULTS = %w[completed empty failed].freeze

  # What happens to the words of a kind of audio once they are in. A kind
  # not listed is only transcribed.
  FOLLOWUPS = { "newscast" => "Newscasts" }.freeze

  module_function

  def submit!(io:, filename:, media_type:, kind:, ref:, title: nil, duration: nil, meta: {})
    kind = kind.to_s.strip
    ref = ref.to_s.strip
    raise Invalid, "a transcription needs a kind (newscast, or a word of the surface's own)" if kind.blank?
    raise Invalid, "a transcription needs a ref: the surface's own name for this audio, so sending it twice is harmless" if ref.blank?
    raise Invalid, "meta must be a JSON object" unless meta.is_a?(Hash)

    existing = Transcription.find_by(realm: Current.clearance, kind: kind, ref: ref)
    return [ existing, false ] if existing

    media_type = media_type.to_s.split(";").first.to_s.strip.downcase
    raise Invalid, "audio must be audio/* (got #{media_type.presence || 'nothing'})" unless media_type.start_with?("audio/")

    bytes = io.read(MAX_BYTES + 1).to_s.b
    raise Invalid, "audio is empty" if bytes.empty?
    raise Invalid, "audio is over #{MAX_BYTES / 1.megabyte} MB; send less (mono 16 kHz Opus is plenty for speech)" if bytes.bytesize > MAX_BYTES

    row = Transcription.transaction do
      Transcription.create!(
        realm: Current.clearance, principal: Current.principal, surface: Current.surface,
        kind: kind, ref: ref, title: title.presence, duration: duration.presence&.to_f,
        filename: File.basename(filename.to_s).presence || "audio", media_type: media_type,
        audio_size: bytes.bytesize, meta: meta
      ).tap { |t| TranscriptionAudio.create!(transcription: t, realm: t.realm, bytes: bytes) }
    end
    [ row, true ]
  rescue ActiveRecord::RecordNotUnique
    [ Transcription.find_by!(realm: Current.clearance, kind: kind, ref: ref), false ]
  end

  # What the next lease would hand out, counting the expired leases it would
  # reclaim first (as KAT's GET /gpu/queues does), and what is held now.
  def queues
    stale = Transcription.lease_expired.count
    { "transcription" => { "pending" => Transcription.pending.count + stale,
                           "leased" => Transcription.leased.count - stale } }
  end

  # Up to `count` of the oldest pending rows, each with a fresh lease token.
  # Expired leases go back first; one that has used its attempts fails, so
  # a recording that kills the worker every time stops being handed out.
  def lease!(count)
    count = count.to_i.clamp(1, MAX_LEASE)
    Transcription.transaction do
      reclaim!
      rows = Transcription.pending.order(:created_at, :id).limit(count).lock("FOR UPDATE SKIP LOCKED").to_a
      rows.each do |row|
        row.update!(status: "leased", lease_token: SecureRandom.hex(16), leased_at: Time.current,
                    attempts: row.attempts + 1)
      end
    end
  end

  def reclaim!
    Transcription.lease_expired.lock("FOR UPDATE SKIP LOCKED").each do |row|
      if row.attempts >= Transcription::MAX_ATTEMPTS
        settle!(row, status: "failed", error: "the lease ran out #{row.attempts} times; never finished")
      else
        row.update!(status: "pending", lease_token: nil, leased_at: nil)
      end
    end
  end

  # The worker's answer. A failure with attempts left goes back in the
  # queue; anything else settles the row, drops its audio, and (completed
  # only) starts what its kind is for.
  def complete!(row, token, status:, text: nil, language: nil, model: nil, segments: nil, error: nil)
    status = status.to_s
    raise Invalid, "status must be one of #{RESULTS.join(', ')}" unless RESULTS.include?(status)
    raise Invalid, "the transcript is over #{MAX_TEXT_BYTES / 1.megabyte} MB" if text.to_s.bytesize > MAX_TEXT_BYTES
    raise Invalid, "segments must be a list" unless segments.nil? || segments.is_a?(Array)

    Transcription.transaction do
      row.lock!
      raise Stale, "transcription #{row.id} is not leased to this token any more" unless row.lease_held?(token)

      if status == "failed" && row.attempts < Transcription::MAX_ATTEMPTS
        row.update!(status: "pending", lease_token: nil, leased_at: nil, error: error.to_s.truncate(10_000))
      elsif status == "failed"
        settle!(row, status: "failed", error: error.to_s.truncate(10_000), model: model)
      else
        settle!(row, status: status, text: status == "empty" ? "" : text.to_s, language: language, model: model,
                     segments: status == "empty" ? [] : Array(segments), error: nil)
      end
    end
    TranscriptionFollowupJob.perform_later(row.id) if row.status == "completed" && followup_for(row)
    row
  end

  # Hand a lease back unfinished (a game started; the worker is stopping).
  # The attempt is refunded so interruptions never push audio toward failed.
  # Releasing a lease that is already gone is not an error.
  def release!(row, token)
    Transcription.transaction do
      row.lock!
      next unless row.lease_held?(token)

      row.update!(status: "pending", lease_token: nil, leased_at: nil, attempts: [ row.attempts - 1, 0 ].max)
    end
    row
  end

  def settle!(row, **attributes)
    row.update!(attributes.merge(lease_token: nil, leased_at: nil, completed_at: Time.current))
    TranscriptionAudio.where(transcription_id: row.id).delete_all
  end

  # The module that knows what a kind's words are for, if any.
  def followup_for(row)
    FOLLOWUPS[row.kind]&.constantize
  end

  # Run (or run again) what the row's kind is for. -> the row, its result or
  # followup_error set. Never raises for the follow-up's own failure.
  def followup!(row)
    handler = followup_for(row) or return row
    raise Invalid, "transcription #{row.id} is #{row.status}; only a completed one has words to use" unless row.status == "completed"

    result = handler.call(row)
    row.update!(result: result, followup_error: nil)
    row
  rescue Invalid
    raise
  rescue StandardError => e
    Rails.error.report(e, handled: true, severity: :error, source: "hob.transcription")
    row.update!(followup_error: "#{e.class.name.demodulize}: #{e.message}".truncate(2_000))
    row
  end
end
