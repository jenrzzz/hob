require "net/http"

# Steam's Web API, for one question: what is this account playing now
# (DAYBOOK.md)? The key is the household's (STEAM_API_KEY). Steam answers with
# what the account's privacy settings let it show.
module Steam
  class Error < StandardError; end
  class NotFound < Error; end
  class Unavailable < Error; end

  HOST = "api.steampowered.com".freeze
  BATCH = 100 # Steam's most accounts in one request
  ID = /\A7656119\d{10}\z/
  PROFILE = %r{\A(?:https?://)?(?:www\.)?steamcommunity\.com/(profiles|id)/([^/?#]+)}i
  VANITY = /\A[\w-]{2,64}\z/
  PUBLIC = 3
  TIMEOUT = 10

  # Tests inject a lambda (path, params) -> [ status, body ].
  mattr_accessor :transport

  module_function

  def configured? = key.present?

  # A SteamID64, a profile's address, or its custom name -> { id, name }
  def account(text)
    kind, named = text.to_s.strip.match(PROFILE)&.captures
    named ||= text.to_s.strip
    id = named if named.match?(ID)
    raise NotFound, "that is not a Steam profile" if id.nil? && (kind&.downcase == "profiles" || !named.match?(VANITY))

    id ||= ask("ISteamUser/ResolveVanityURL/v1/", vanityurl: named)["steamid"]
    player = players([ id ]).first if id
    raise NotFound, "Steam knows no profile #{named.inspect}" if player.nil?
    raise NotFound, "that Steam profile is private, so hob could not see what it plays" unless player["communityvisibilitystate"] == PUBLIC

    { id: player["steamid"], name: player["personaname"] }
  end

  # -> { id => the game's name, or nil when in none }, for those Steam answered of
  def playing(ids)
    ids.each_slice(BATCH).flat_map { |some| players(some) }.to_h do |player|
      [ player["steamid"], player["gameextrainfo"].to_s.squish.presence || ("a game" if player["gameid"].present?) ]
    end
  end

  def players(ids) = Array(ask("ISteamUser/GetPlayerSummaries/v2/", steamids: ids.join(","))["players"])

  def ask(path, **params)
    raise Unavailable, "hob has no Steam key (STEAM_API_KEY)" unless configured?

    status, body = (transport || method(:request)).call(path, params)
    raise Unavailable, "Steam refused hob's key" if [ 401, 403 ].include?(status)
    raise Unavailable, "Steam answered #{status}" unless status == 200

    response = JSON.parse(body)
    (response["response"] if response.is_a?(Hash)) || {}
  rescue JSON::ParserError
    raise Unavailable, "Steam's answer made no sense"
  end

  # Never the request's address in an error: the key is in it.
  def request(path, params)
    uri = URI::HTTPS.build(host: HOST, path: "/#{path}", query: params.merge(key: key).to_query)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) { |http| http.get(uri.request_uri) }
    [ response.code.to_i, response.body ]
  rescue SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise Unavailable, "Steam could not be reached (#{e.class.name})"
  end

  def key = ENV["STEAM_API_KEY"].presence
end
