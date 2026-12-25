require "net/http"

# Last.fm's API, for what an account has listened to and is listening to now
# (DAYBOOK.md). The key is the household's (LASTFM_API_KEY); no one signs in,
# so it is what anyone can see of the account.
module Lastfm
  class Error < StandardError; end
  class NotFound < Error; end
  class Unavailable < Error; end

  Play = Struct.new(:song, :at) # at nil: playing now

  HOST = "ws.audioscrobbler.com".freeze
  PROFILE = %r{\A(?:https?://)?(?:www\.)?last\.fm/(?:\w\w/)?user/([^/?#]+)}i
  NAME = /\A[\w-]{2,64}\z/
  PAGE = 100
  NO_SUCH = 6
  HIDDEN = 17
  BAD_KEY = [ 10, 26 ].freeze
  TIMEOUT = 10

  # Tests inject a lambda (params) -> [ status, body ].
  mattr_accessor :transport

  module_function

  def configured? = key.present?

  # A name, or a profile's address -> the account's name. What it has played
  # is asked for too, since an account can hide that.
  def account(text)
    name = text.to_s.strip.then { |given| given.match(PROFILE)&.captures&.first || given }
    raise NotFound, "that is not a Last.fm user" unless name.match?(NAME)

    name = ask("user.getinfo", user: name).dig("user", "name") || name
    plays(name, from: 1.day.ago)
    name
  end

  # Newest first, a page at a time.
  def plays(name, from:, page: 1)
    tracks = ask("user.getrecenttracks", user: name, from: from.to_i, limit: PAGE, page: page).dig("recenttracks", "track")
    # One alone comes without its list.
    (tracks.is_a?(Hash) ? [ tracks ] : Array(tracks)).filter_map do |track|
      now = track.dig("@attr", "nowplaying") == "true"
      at = track.dig("date", "uts").to_i
      song = [ track["name"], track.dig("artist", "#text") ].map { |words| words.to_s.squish.presence }.compact.join(" by ")
      Play.new(song, (Time.at(at).utc unless now)) if song.present? && (now || at.positive?)
    end
  end

  def ask(method, **params)
    raise Unavailable, "hob has no Last.fm key (LASTFM_API_KEY)" unless configured?

    status, body = (transport || Lastfm.method(:request)).call(params.merge(method: method))
    answer = JSON.parse(body)
    raise Unavailable, "Last.fm's answer made no sense" unless answer.is_a?(Hash)

    case answer["error"]
    when nil then status == 200 ? answer : raise(Unavailable, "Last.fm answered #{status}")
    when NO_SUCH then raise NotFound, "Last.fm knows no such user"
    when HIDDEN then raise NotFound, "that account hides its recent listening: turn that off in Last.fm's privacy settings"
    when *BAD_KEY then raise Unavailable, "Last.fm refused hob's key"
    else raise Unavailable, "Last.fm refused: error #{answer['error']}"
    end
  rescue JSON::ParserError
    raise Unavailable, "Last.fm answered #{status}"
  end

  # Never the request's address in an error: the key is in it.
  def request(params)
    uri = URI::HTTPS.build(host: HOST, path: "/2.0/", query: params.merge(api_key: key, format: "json").to_query)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri, "User-Agent" => "hob/1")
    end
    [ response.code.to_i, response.body ]
  rescue SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise Unavailable, "Last.fm could not be reached (#{e.class.name})"
  end

  def key = ENV["LASTFM_API_KEY"].presence
end
