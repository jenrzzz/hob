module V1
  # Transcriptions (TRANSCRIPTIONS.md). A surface hands over audio and polls;
  # a GPU worker leases, downloads, and answers, in the same shape as KAT's
  # queue (kat doc/TRANSCRIPTION_WORKER_API.md), so one worker serves both.
  #
  # A surface (or a person):
  #   POST /v1/transcriptions               multipart: audio, kind, ref, title?, duration?, meta? (a JSON object)
  #                                         → 202 queued, 200 when this ref was handed over before
  #   GET  /v1/transcriptions/:id           ?text=1 adds the text and segments
  # The worker (or a person):
  #   GET  /v1/transcriptions/queues        → { queues: { transcription: { pending, leased } }, at }
  #   POST /v1/transcriptions/lease         { count } → { jobs: [{ id, download_url, filename, duration, lease_token, lease_expires_at }] }
  #   GET  /v1/transcriptions/:id/audio     Range honoured
  #   POST /v1/transcriptions/:id           { lease_token, status, text, language, model, segments, error } → 200 | 409 | 422
  #   POST /v1/transcriptions/:id/release   { lease_token } → 200
  # A person:
  #   POST /v1/transcriptions/:id/followup  do what the kind is for again (after a failure)
  class TranscriptionsController < ApplicationController
    include ByteRange

    before_action :require_worker_or_person!, only: %i[queues lease audio submit release]
    before_action :require_trusted!, only: :followup

    rescue_from Transcriptions::Invalid do |e|
      render json: { error: e.message }, status: :unprocessable_entity
    end

    rescue_from Transcriptions::Stale do |e|
      render json: { error: e.message }, status: :conflict
    end

    def create
      audio = params[:audio]
      unless audio.respond_to?(:read)
        return render json: { error: "audio must be a file part (multipart/form-data)" }, status: :unprocessable_entity
      end

      row, created = Transcriptions.submit!(
        io: audio, filename: audio.original_filename, media_type: audio.content_type,
        kind: params[:kind], ref: params[:ref], title: params[:title], duration: params[:duration], meta: meta_param
      )
      render json: serialize(row), status: created ? :accepted : :ok
    end

    def show
      render json: serialize(transcription, text: params[:text].present?)
    end

    def queues
      render json: { queues: Transcriptions.queues, at: Time.current.iso8601 }
    end

    def lease
      jobs = Transcriptions.lease!(params[:count] || 1).map do |row|
        { id: row.id, download_url: "#{public_base}/v1/transcriptions/#{row.id}/audio", filename: row.filename,
          duration: row.duration, lease_token: row.lease_token, lease_expires_at: row.lease_expires_at.utc.iso8601 }
      end
      render json: { jobs: jobs }
    end

    def audio
      row = transcription
      audio = row.audio or raise ActiveRecord::RecordNotFound
      bytes = audio.bytes
      response.headers["Accept-Ranges"] = "bytes"
      first, last = byte_range(bytes.bytesize)
      return head :range_not_satisfiable, "Content-Range" => "bytes */#{bytes.bytesize}" if first == :unsatisfiable

      if first
        response.headers["Content-Range"] = "bytes #{first}-#{last}/#{bytes.bytesize}"
        send_data bytes.byteslice(first..last), type: row.media_type, disposition: "inline", status: :partial_content
      else
        send_data bytes, type: row.media_type, disposition: "inline", filename: row.filename
      end
    end

    def submit
      Transcriptions.complete!(
        transcription, params[:lease_token],
        status: params[:status], text: params[:text], language: params[:language], model: params[:model],
        segments: params[:segments].nil? ? nil : Array(params.to_unsafe_h[:segments]).map { |s| s.respond_to?(:to_h) ? s.to_h : s },
        error: params[:error]
      )
      render json: { ok: true }
    end

    def release
      Transcriptions.release!(transcription, params[:lease_token])
      render json: { ok: true }
    end

    def followup
      render json: serialize(Transcriptions.followup!(transcription))
    end

    private

    def transcription
      @transcription ||= Transcription.find(params[:id])
    end

    # meta arrives as a JSON string in a multipart form; a JSON body's is an object.
    def meta_param
      raw = params[:meta]
      return {} if raw.blank?
      return raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)

      parsed = JSON.parse(raw.to_s)
      raise Transcriptions::Invalid, "meta must be a JSON object" unless parsed.is_a?(Hash)

      parsed
    rescue JSON::ParserError
      raise Transcriptions::Invalid, "meta is not JSON"
    end

    def public_base
      ENV["HOB_CLIENT_URL"].presence&.chomp("/") || request.base_url
    end

    def serialize(row, text: false)
      { id: row.id, kind: row.kind, ref: row.ref, title: row.title, status: row.status, attempts: row.attempts,
        duration: row.duration, audio_size: row.audio_size, language: row.language, model: row.model,
        meta: row.meta, result: row.result.presence, error: row.error, followup_error: row.followup_error,
        text: (row.text if text), segments: (row.segments if text),
        created_at: row.created_at, completed_at: row.completed_at }.compact
    end
  end
end
