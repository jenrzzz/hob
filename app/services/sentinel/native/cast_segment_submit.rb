module Sentinel
  module Native
    # cast.segment.submit: a guest on a cast (CASTS.md; Casts::Segments)
    # hands over its own recorded segment for an edition, ahead of time.
    # The guest is the asking agent, matched against the cast's `guests`
    # config, never an argument. The bytes are sniffed for an mp3, timed,
    # and kept at the cast's realm; nothing from above that realm goes in.
    # Handing it over makes nothing: the episode is made when the briefing
    # comes, and one already made says so.
    #
    # The request row is the audit entry, and it keeps no audio: once the
    # handler has run, audio_base64 there becomes the bytes' size and
    # digest. The segment holds the bytes, and is pruned with its episode.
    class CastSegmentSubmit < Base
      ARGUMENTS = %w[cast audio_base64 transcript headline edition].freeze
      NOTICE = "The segment is kept for that edition's episode, which is made when the briefing arrives. Sending " \
               "another for the same edition replaces it.".freeze

      CAPABILITY = {
        "name" => "cast.segment.submit",
        "description" => "Hand a cast your own recorded segment for one edition, ahead of time: an mp3 (base64), its " \
                         "transcript, and an optional headline. You must be one of the cast's guests; the segment is " \
                         "spliced into that edition's episode when it is made. edition defaults to today where the " \
                         "household is. Sending again for the same edition replaces the last one. Returns { cast, " \
                         "edition, guest, seconds, bytes, sha256, episode: \"pending\" or \"already made\", notice }; " \
                         "\"already made\" means the episode went out without it. Bytes that are not an mp3, malformed " \
                         "base64, more than 10 MB, longer than your max_seconds on that cast, or a request at a " \
                         "clearance above the cast's realm are refused.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "required" => %w[cast audio_base64 transcript],
          "properties" => {
            "cast" => { "type" => "string", "description" => "the cast's slug" },
            "audio_base64" => { "type" => "string", "description" => "the mp3's bytes, base64 (at most 10 MB decoded)" },
            "transcript" => { "type" => "string", "maxLength" => Casts::Segments::MAX_TRANSCRIPT,
                              "description" => "what is said in the segment" },
            "headline" => { "type" => "string", "maxLength" => Casts::Segments::MAX_HEADLINE,
                            "description" => "a line the hosts can introduce it with" },
            "edition" => { "type" => "string", "maxLength" => 80,
                           "description" => "the edition it is for, as the cast names them (a date, usually); defaults to today" }
          },
          "additionalProperties" => false
        }
      }.freeze

      def call
        unknown = arguments.keys - ARGUMENTS
        raise Error, "unknown argument#{'s' if unknown.size > 1} #{unknown.join(', ')}" if unknown.any?

        cast = ::Cast.find_by(slug: require_argument(:cast).to_s)
        raise Error, "no cast #{arguments['cast'].to_s.inspect}" if cast.nil?

        bytes = decode!(require_argument(:audio_base64))
        segment = Casts::Segments.submit!(cast, principal: request.principal, audio: bytes, transcript: arguments["transcript"],
                                                headline: arguments["headline"], edition: arguments["edition"])
        { "cast" => cast.slug, "edition" => segment.edition, "guest" => segment.guest, "seconds" => segment.seconds,
          "bytes" => segment.audio_size, "sha256" => Digest::SHA256.hexdigest(bytes), "episode" => segment.episode_state,
          "notice" => NOTICE }
      rescue Casts::Invalid => e
        raise Error, e.message
      ensure
        forget_audio!(bytes)
      end

      private

      def decode!(value)
        raise Error, "audio_base64 must be a string" unless value.is_a?(String)

        Base64.strict_decode64(value)
      rescue ArgumentError
        raise Error, "audio_base64 is not valid base64"
      end

      # What the row keeps of the audio, once the handler is done with it.
      def forget_audio!(bytes)
        return unless request.respond_to?(:arguments=) && arguments["audio_base64"].present?

        kept = bytes ? "#{bytes.bytesize} bytes, sha256:#{Digest::SHA256.hexdigest(bytes)}, not kept here" : "not kept here"
        request.arguments = arguments.merge("audio_base64" => kept)
      end
    end
  end
end
