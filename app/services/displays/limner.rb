require "net/http"

module Displays
  # limner (DISPLAY.md, "Frames: limner"): the render service, HTML or a URL
  # in, an e-ink image out. This class is the whole of what hob knows of it.
  #
  #   LIMNER_URL   where it listens, on the tailnet (http://cadance.tailnet:8390)
  #   LIMNER_KEY   its bearer key
  #
  # Tests inject a lambda (body Hash) -> [status, bytes, headers] as
  # `transport`, as the other HTTP adapters do, so nothing touches the network.
  module Limner
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30 # limner's own render deadline is 15 s, and a queue in front of it

    mattr_accessor :transport

    module_function

    def configured?
      transport.present? || ENV["LIMNER_URL"].present?
    end

    # What a page's <link> points at for the kit stylesheet: limner serves it
    # to the pages it renders, and nothing else can reach it.
    def kit_url(path = "eink.css")
      "#{ENV.fetch('LIMNER_KIT_BASE', '/kit')}/#{path}"
    end

    # POST /render. -> the image bytes; Displays::Unavailable when limner
    # cannot be reached or will not draw it.
    def render(body)
      status, bytes, = transport ? transport.call(body) : post(body)
      return bytes.b if status == 200

      message = begin
        JSON.parse(bytes.to_s)["error"]
      rescue JSON::ParserError
        nil
      end
      raise Displays::Unavailable, "limner answered #{status}#{": #{message}" if message}"
    end

    def post(body)
      base = ENV["LIMNER_URL"].presence or raise Displays::Unavailable, "LIMNER_URL is not set"
      uri = URI.join(base.chomp("/") + "/", "render")
      request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json", "Authorization" => "Bearer #{ENV['LIMNER_KEY']}")
      request.body = JSON.generate(body)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                 open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(request) }
      [ response.code.to_i, response.body.to_s, response.to_hash ]
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError => e
      raise Displays::Unavailable, "limner could not be reached: #{e.class}: #{e.message}"
    end
  end
end
