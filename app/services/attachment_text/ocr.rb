require "net/http"

module AttachmentText
  # Text off a picture, by way of lorgnette (mac/lorgnette): Apple's text
  # recognizer behind an HTTP endpoint, on a Mac in the house. The bytes go
  # there and nowhere else, and it keeps nothing. This class is the whole of
  # what hob knows of it.
  #
  #   HOB_OCR_URL   where it listens, on the tailnet (http://100.64.0.1:8381)
  #   HOB_OCR_KEY   its bearer key
  #
  # With no HOB_OCR_URL there is no OCR, and a scan reads as it always did:
  # no text, and a reason. Tests inject a lambda (bytes, pages) ->
  # [status, body] as `transport`, so nothing touches the network.
  module Ocr
    TYPES = %r{\A(application/pdf|image/(jpe?g|png|hei[cf]|tiff?|gif|webp|bmp))\b}i
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 60 # lorgnette gives up on a document at 50 s
    NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Net::HTTPBadResponse, SocketError,
                       SystemCallError, OpenSSL::SSL::SSLError, IOError ].freeze

    # The Mac is away, or lorgnette is still starting.
    class Unavailable < StandardError; end

    mattr_accessor :transport

    module_function

    def reads?(type)
      (transport.present? || ENV["HOB_OCR_URL"].present?) && type.to_s.match?(TYPES)
    end

    # -> Result. Never raises: OCR is a second try at something that had no
    # text anyway, so a failure is a reason, not a failed request.
    def extract(bytes, pages: nil)
      status, body = (transport || method(:post)).call(bytes, pages && "#{pages.first}-#{pages.last}")
      answer = parse(body)
      return failed(status, answer) unless status == 200 && answer["text"].is_a?(String)

      text = answer["text"].strip.presence
      Result.new(text: text, pages: answer["pages"], method: ("ocr" if text), reason: reason(answer, text, pages))
    rescue Unavailable => e
      Rails.error.report(e, handled: true, severity: :warning, source: "hob.attachment.ocr")
      Result.new(text: nil, reason: "a picture of text, and the OCR service could not be reached; try again later")
    end

    # A page range longer than lorgnette reads at once comes back short, and
    # the caller has to be told: the text alone looks complete.
    def reason(answer, text, asked)
      first, last = answer["pages_read"].to_s.split("-").map(&:to_i)
      wanted = [ asked&.last, answer["pages"].to_i ].compact.min
      notes = []
      notes << "OCR found no text" if text.nil?
      if last && last < wanted
        notes << "only pages #{first}-#{last} of #{answer['pages']} were read; ask for the rest with pages, from #{last + 1}"
      end
      notes.join("; ").presence
    end

    def failed(status, answer)
      message = answer.dig("error", "message")
      # The document's own trouble (locked, damaged) is an answer; the rest is ours.
      return Result.new(text: nil, reason: "OCR could not read it: #{message}") if message && [ 413, 415, 422 ].include?(status)

      raise Unavailable, "lorgnette answered #{status}#{": #{message}" if message}"
    end

    def parse(body)
      answer = JSON.parse(body.to_s)
      answer.is_a?(Hash) ? answer : {}
    rescue JSON::ParserError
      {}
    end

    def post(bytes, pages)
      uri = URI.join("#{ENV.fetch('HOB_OCR_URL').chomp('/')}/", "v1/ocr")
      uri.query = URI.encode_www_form("pages" => pages) if pages
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/octet-stream", "Authorization" => "Bearer #{ENV['HOB_OCR_KEY']}")
      request.body = bytes
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: OPEN_TIMEOUT,
                                 read_timeout: READ_TIMEOUT, max_retries: 0) { |http| http.request(request) }
      [ response.code.to_i, response.body ]
    rescue *NETWORK_ERRORS => e
      raise Unavailable, "lorgnette could not be reached: #{e.class}: #{e.message}"
    end
  end
end
