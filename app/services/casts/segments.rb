require "tempfile"

module Casts
  # Guest segments: an agent the cast names in its `guests` config hands
  # over a recorded mp3 for an edition, ahead of time, and the episode for
  # that edition plays it. Handing it over makes nothing: the episode is
  # still made when the surface sends the briefing. Nothing from above the
  # cast's realm may enter it, and the segment is kept at the cast's realm.
  module Segments
    MAX_BYTES = 10.megabytes
    MAX_TRANSCRIPT = 4_000
    MAX_HEADLINE = 200

    module_function

    # -> the CastSegment, new or replacing the guest's last one for this
    # edition. `audio` is the mp3's bytes. Raises Casts::Invalid.
    def submit!(cast, principal:, audio:, transcript:, headline: nil, edition: nil)
      name = principal.respond_to?(:name) ? principal.name : principal.to_s
      guest = cast.guests.find { |g| g["principal"] == name }
      raise Invalid, "#{name} is not a guest on #{cast.slug}" if guest.nil?

      clearance = Clearance.current
      if clearance && Realm.rank_of(clearance) > Realm.rank_of(cast.realm)
        raise Invalid, "#{cast.slug} is a #{cast.realm} show, and this request is at #{clearance}: nothing from above a cast's realm goes into it"
      end

      edition = (edition.presence || today).to_s.strip
      raise Invalid, "an edition is at most 80 characters" if edition.length > 80

      transcript = transcript.to_s.strip
      raise Invalid, "a segment needs a transcript: what is said in it" if transcript.blank?

      bytes = audio.to_s.b
      raise Invalid, "the audio is empty" if bytes.empty?
      raise Invalid, "the audio is #{bytes.bytesize} bytes, over the #{MAX_BYTES} byte limit" if bytes.bytesize > MAX_BYTES
      raise Invalid, "the audio is not an mp3" unless mp3?(bytes)

      seconds = duration(bytes).to_f
      raise Invalid, "the audio has no length" unless seconds.positive?
      if seconds > guest["max_seconds"].to_f
        raise Invalid, "the segment runs #{seconds.round(1)} seconds; #{guest['name']}'s are at most #{guest['max_seconds']}"
      end

      store!(cast, guest, name, edition, bytes, seconds, transcript.truncate(MAX_TRANSCRIPT),
             headline.to_s.strip.truncate(MAX_HEADLINE).presence)
    end

    # The edition's segments, in the order the cast lists its guests, and
    # only for guests it still lists.
    def for(cast, edition)
      order = cast.guests.map { |g| g["key"] }
      CastSegment.where(cast_id: cast.id, edition: edition.to_s).select { |s| order.include?(s.guest) }
                 .sort_by { |s| order.index(s.guest) }
    end

    # Today where the household is, as the edition a segment is for when it
    # names none (as Casts::Script reads the zone).
    def today
      zone = ActiveSupport::TimeZone[ENV["HOB_TIME_ZONE"].to_s] || ActiveSupport::TimeZone["UTC"]
      zone.today.iso8601
    end

    # An ID3 tag, or an MPEG layer III frame's sync word. The declared type
    # is never asked: the bytes say what they are.
    def mp3?(bytes)
      return true if bytes.start_with?("ID3")

      bytes.getbyte(0) == 0xFF && (bytes.getbyte(1).to_i & 0xE6) == 0xE2
    end

    def duration(bytes)
      Tempfile.create([ "segment", ".mp3" ], binmode: true) do |file|
        file.write(bytes)
        file.flush
        Mixer.probe(file.path)
      end
    rescue Mixer::Failed
      raise Invalid, "the audio could not be read as an mp3"
    end

    def store!(cast, guest, name, edition, bytes, seconds, transcript, headline)
      key = AudioClip.key_for("segment", cast.id, edition, guest["key"], Digest::SHA256.hexdigest(bytes))
      CastSegment.transaction do
        AudioClip.store!(realm: cast.realm, key: key, kind: "segment", bytes: bytes,
                         meta: { "cast" => cast.slug, "edition" => edition, "guest" => guest["key"] })
        segment = CastSegment.lock.find_or_initialize_by(cast_id: cast.id, edition: edition, guest: guest["key"])
        old_key = segment.audio_key
        segment.update!(principal: name, headline: headline, transcript: transcript, audio_key: key,
                        audio_size: bytes.bytesize, duration_ms: (seconds * 1000).round, realm: cast.realm)
        AudioClip.where(realm: cast.realm, key: old_key).delete_all if old_key && old_key != key
        segment
      end
    rescue ActiveRecord::RecordNotUnique
      raise Invalid, "another copy of #{guest['key']}'s segment for #{edition} landed at the same moment; send it again to replace it"
    end
  end
end
