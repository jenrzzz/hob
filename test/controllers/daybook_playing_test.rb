require "test_helper"

# Music and games in a person's day (DAYBOOK.md), from Last.fm and Steam.
class DaybookPlayingTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  STEAM_ID = "76561198000000001".freeze
  KEYS = %w[LASTFM_API_KEY STEAM_API_KEY].freeze

  setup do
    travel_to Time.utc(2026, 12, 25, 20)
    @kept = KEYS.index_with { |name| ENV[name] }
    KEYS.each { |name| ENV[name] = "sekrit" }
    @tracks = []
    @now = nil
    @game = {}
    @asked = []
    Lastfm.transport = ->(params) { lastfm(params) }
    Steam.transport = ->(path, params) { steam(path, params) }
    @phone = key
  end

  teardown do
    Lastfm.transport = Steam.transport = nil
    KEYS.each { |name| ENV[name] = @kept[name] }
  end

  def key(principal = @principal, elevated: false)
    token = ApiKey.issue!(principal: principal, surface: "app:Test iPhone", default_clearance: "intimate")
    ApiKey.authenticate(token).update!(elevated_until: 5.minutes.from_now) if elevated
    { "Authorization" => "Bearer #{token}" }
  end

  def lastfm(params)
    @asked << params
    return [ 200, @error.to_json ] if @error
    return [ 200, { user: { name: "Jenner_FM" } }.to_json ] if params[:method] == "user.getinfo"

    all = @tracks.select { |_, at| Time.iso8601(at).to_i >= params[:from] }.sort_by(&:last).reverse
    page = all.each_slice(params[:limit]).to_a[params[:page] - 1].to_a.map do |(name, artist), at|
      { name: name, artist: { "#text": artist }, date: { uts: Time.iso8601(at).to_i.to_s } }
    end
    page.unshift({ name: @now[0], artist: { "#text": @now[1] }, "@attr": { nowplaying: "true" } }) if @now
    [ 200, { recenttracks: { track: page.size == 1 ? page.first : page } }.to_json ]
  end

  def steam(path, params)
    return [ 403, "<html>" ] if @steam_down
    return [ 200, { response: params[:vanityurl] == "jenner" ? { success: 1, steamid: STEAM_ID } : { success: 42 } }.to_json ] if path.include?("Vanity")

    player = { steamid: STEAM_ID, personaname: "Jen", communityvisibilitystate: @visibility || 3 }.merge(@game)
    [ 200, { response: { players: params[:steamids].split(",").include?(STEAM_ID) ? [ player ] : [] } }.to_json ]
  end

  def set(**settings)
    perform_enqueued_jobs { patch "/v1/daybook", params: settings, headers: @phone, as: :json }
    assert_response :ok, response.body
    body
  end

  def heard(name, at, artist: "Low") = @tracks << [ [ name, artist ], "2026-12-#{at}Z" ]

  def log(headers: @phone)
    get "/v1/daybook", params: { from: "2026-12-01T00:00:00Z", to: "2026-12-27T00:00:00Z" }, headers: headers
    body["entries"]
  end

  def lines(entries = log) = entries.map { |e| [ e["activity"], e["from"][8, 8], e["to"][8, 8] ] }

  def facets(realm: "personal")
    as(@principal, realm: realm) { Situation.get({ "person" => @principal.name })["people"].sole["facets"] }.reject { |f| f["stale"] }
      .map { |f| [ f["kind"], f["value"]["title"], f["value"]["since"][11, 5] ] }
  end

  def play(game, minutes)
    @game = game ? { gameid: "1", gameextrainfo: game } : {}
    (minutes / 2).times { SteamJob.perform_now; travel 2.minutes }
  end

  test "songs become stretches of music, with what was playing now for presence" do
    heard "Monkey", "25T18:00:00"
    heard "Silver Rider", "25T18:04:00"
    heard "Monkey", "25T19:30:00"
    heard "Too old", "01T10:00:00"
    @now = [ "Words", "Low" ]
    set log: true, lastfm: "https://www.last.fm/user/jenner_fm"
    assert_equal "Jenner_FM", body["lastfm"]
    assert_equal [ [ "listening to music", "25T18:00", "25T18:08" ], [ "listening to music", "25T19:30", "25T19:34" ] ], lines
    assert_equal [ "Monkey by Low", "Silver Rider by Low" ], log.first["details"]
    assert_empty facets, "the log is not presence"

    set presence: true
    LastfmJob.perform_now
    assert_equal [ [ "music", "Words by Low", "20:00" ] ], facets
    assert_empty facets(realm: "household")
    travel 4.minutes
    LastfmJob.perform_now
    assert_equal [ [ "music", "Words by Low", "20:00" ] ], facets
    @now = nil
    LastfmJob.perform_now
    assert_empty facets
  end

  test "a song told of late joins the stretch it belongs to, and asking again changes nothing" do
    heard "One", "25T18:00:00"
    heard "Three", "25T18:30:00"
    set log: true, lastfm: "jenner_fm"
    assert_equal 2, log.size
    heard "Two", "25T18:15:00"
    3.times { LastfmJob.perform_now }
    assert_equal [ [ "listening to music", "25T18:00", "25T18:34" ] ], lines
    assert_equal 3, ActivitySpan.count
  end

  test "a first look goes back page by page, and later ones only until nothing is new" do
    250.times { |i| @tracks << [ [ "Song #{i}", "Low" ], (Time.utc(2026, 12, 25, 19) - (i * 4).minutes).iso8601 ] }
    set log: true, lastfm: "jenner_fm"
    assert_equal 250, ActivitySpan.count
    assert_equal 1, log.size
    assert_equal Daybook::SONGS, log.sole["details"].size
    @asked.clear
    LastfmJob.perform_now
    assert_equal 1, @asked.size
  end

  test "a game lasts as long as Steam says, through a short silence" do
    set log: true, presence: true, steam: "https://steamcommunity.com/id/jenner/"
    assert_equal "Jen", body["steam"]
    @game = { gameid: "1", gameextrainfo: "Hades II" }
    SteamJob.perform_now
    assert_empty log, "seen once is not yet time spent"
    play "Hades II", 30
    @steam_down = true
    play "Hades II", 6
    @steam_down = false
    play "Hades II", 10
    assert_equal [ [ "game", "Hades II", "20:00" ] ], facets
    play nil, 20
    assert_empty facets
    play "Balatro", 10
    assert_equal [ [ "playing Hades II", "25T20:00", "25T20:44" ], [ "playing Balatro", "25T21:06", "25T21:14" ] ], lines
  end

  test "unlinking stops it and ends what was said, and leaves the log" do
    @now = [ "Words", "Low" ]
    heard "Monkey", "25T18:00:00"
    set log: true, presence: true, lastfm: "jenner_fm", steam: STEAM_ID
    play "Hades II", 4
    assert_equal %w[game music], facets.map(&:first).sort
    set lastfm: "", steam: nil
    assert_nil body["steam"]
    assert_empty facets
    @asked.clear
    heard "Later", "25T20:01:00"
    LastfmJob.perform_now
    SteamJob.perform_now
    assert_empty @asked
    assert_equal 2, log.size
  end

  test "what is taken out does not come back from Last.fm" do
    heard "Embarrassing", "25T18:00:00"
    heard "Fine", "25T19:00:00"
    set log: true, lastfm: "jenner_fm"
    delete "/v1/daybook/entries/#{log.first['id']}", headers: @phone
    assert_response :ok
    LastfmJob.perform_now
    set log: false
    set log: true
    assert_equal [ [ "listening to music", "25T19:00", "25T19:04" ] ], lines
    assert_not ActivitySpan.exists?(activity: "Embarrassing by Low")
    assert_no_match(/Embarrassing/, DaybookEntry.pluck(:details).to_json)

    delete "/v1/daybook", headers: key(elevated: true)
    LastfmJob.perform_now
    set lastfm: "jenner_fm", log: false
    set log: true
    assert_empty log
    assert_equal 0, ActivitySpan.count
  end

  test "an agent finds a song or a game by name, with the grant and not without" do
    heard "Monkey", "25T18:00:00"
    set log: true, lastfm: "jenner_fm"
    native_capabilities!
    muse, = agent("muse", clearance: "personal")
    ask = ->(arguments) { as(muse, realm: "personal") { Sentinel.submit!(agent: muse, capability: "daybook.read", arguments: arguments, reason: "a gift") } }
    assert_equal "denied", ask.({}).status
    policy!(muse, "daybook.read", "allow")
    assert_equal [ "Monkey by Low" ], ask.({ "activity" => "monkey" }).result["entries"].sole["details"]
    assert_empty ask.({ "activity" => "hades" }).result["entries"]
    assert_equal 1, ask.({ "kind" => "music" }).result["entries"].size
  end

  test "an account that can't be read is not linked, and says why" do
    refused = lambda do |settings, words|
      patch "/v1/daybook", params: settings, headers: @phone, as: :json
      assert_response :unprocessable_entity
      assert_match words, body["error"]
      assert_no_match(/sekrit/, response.body)
    end
    refused.({ steam: "nobody" }, /knows no profile/)
    refused.({ steam: "https://example.com/x" }, /not a Steam profile/)
    refused.({ steam: 7 }, /an account is/)
    @visibility = 1
    refused.({ steam: "jenner" }, /private/)
    @error = { error: 17, message: "Login: User required to be logged in" }
    refused.({ lastfm: "jenner_fm" }, /hides its recent listening/)
    @error = { error: 6 }
    refused.({ lastfm: "jenner_fm" }, /no such user/)
    @error = { error: 10 }
    refused.({ lastfm: "jenner_fm" }, /refused hob's key/)
    ENV["LASTFM_API_KEY"] = nil
    refused.({ lastfm: "jenner_fm" }, /no Last.fm key/)
    get "/v1/daybook", params: { from: "2026-12-25", to: "2026-12-26" }, headers: @phone
    assert_equal [ false, true ], body["settings"].values_at("lastfm_available", "steam_available")
  end

  test "a phone does not report songs or games" do
    post "/v1/daybook/spans", params: { person: @principal.name, kind: "game", from: "2026-12-25T00:00:00Z", to: "2026-12-25T20:00:00Z", spans: [] },
                              headers: @phone, as: :json
    assert_response :unprocessable_entity
  end
end
