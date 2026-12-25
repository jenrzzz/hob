require "test_helper"

# /v1/daybook and daybook.read (DAYBOOK.md): a person's day, put together
# from their phone, and what of it anyone else is told.
class DaybookControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  HOME = [ 37.7700, -122.4200 ].freeze
  WORK = [ 37.8000, -122.4000 ].freeze # 3.8 km off

  setup { travel_to Time.utc(2026, 12, 25, 20) }

  def key(principal = @principal, surface: "app:Test iPhone", elevated: false)
    token = ApiKey.issue!(principal: principal, surface: surface, default_clearance: "intimate")
    ApiKey.authenticate(token).update!(elevated_until: 5.minutes.from_now) if elevated
    { "Authorization" => "Bearer #{token}" }
  end

  def phone = @phone ||= key

  def fix(at, (latitude, longitude), **rest)
    { at: "2026-12-25T#{at}Z", latitude: latitude, longitude: longitude, accuracy: 5 }.merge(rest)
  end

  def call(verb, path, params = {}, headers: phone)
    perform_enqueued_jobs { public_send(verb, path, params: params, headers: headers, as: (:json unless verb == :get)) }
    body
  end

  def record(*fixes)
    call :post, "/v1/locations", { person: @principal.name, fixes: fixes }
    assert_equal [], body["refused"]
  end

  def turn_on(**settings)
    call :patch, "/v1/daybook", settings
    assert_response :ok
  end

  # Home until 17:00, a drive, then at work, still.
  def drive(count = 10)
    (1..count).map do |i|
      fix("17:%02d:00" % i, [ HOME[0] + (WORK[0] - HOME[0]) * i / count, HOME[1] + (WORK[1] - HOME[1]) * i / count ], speed: 7)
    end
  end

  def morning
    record fix("15:00:00", HOME), fix("15:05:00", HOME, still: true), fix("17:00:00", HOME), *drive, fix("17:15:00", WORK, still: true)
  end

  def log(from: "2026-12-25T00:00:00Z", to: "2026-12-26T00:00:00Z", headers: phone)
    call(:get, "/v1/daybook", { from: from, to: to }, headers: headers)["entries"]
  end

  def lines(entries = log) = entries.map { |e| [ e["kind"], e["from"][11, 5], e["to"]&.slice(11, 5) ] }

  def whole(entries = log) = entries.map { |e| e.slice("kind", "from", "to", "activity", "distance_m") }

  def name_place(entry, **attrs)
    call :patch, "/v1/daybook/places/#{entry.dig('at', 'id')}", { place: attrs }
    assert_response :ok
  end

  def facets(realm: "personal")
    as(@principal, realm: realm) { Situation.get({ "person" => @principal.name })["people"].sole["facets"] }
      .map { |f| [ f["kind"], f["realm"], f["value"]["place"] || f["value"]["doing"] ] }
  end

  def reader(effect: "allow", capability: "daybook.read", principal: nil)
    native_capabilities!
    muse, = agent("muse", clearance: "personal")
    SentinelPolicy.create!(principal: principal == :every ? nil : muse, capability: capability, effect: effect)
    muse
  end

  def ask(muse, arguments = {}, realm: "personal")
    as(muse, realm: realm) { Sentinel.submit!(agent: muse, capability: "daybook.read", arguments: arguments, reason: "planning") }
  end

  test "nothing is made or told until it is turned on, and then the trail so far is" do
    morning
    assert_empty log
    assert_empty facets
    turn_on log: true
    assert_equal [ %w[stay 15:00 17:01], %w[trip 17:01 17:10], [ "stay", "17:10", nil ] ], lines
    assert_empty facets, "the log is not presence"
  end

  test "the same day comes out however it arrives" do
    turn_on log: true
    morning
    day = whole
    all = LocationFix.order(:at).map { |f| fix(f.at.strftime("%H:%M:%S"), [ f.latitude, f.longitude ], speed: f.speed, still: f.still) }
    [ all.each_slice(1), all.each_slice(4), all.each_slice(3).to_a.reverse ].each do |batches|
      LocationFix.delete_all
      DaybookEntry.delete_all
      batches.each { |batch| record(*batch) }
      assert_equal day, whole
    end
    assert_equal 2, Place.count, "the same two places"
  end

  test "a silence that ends far off is a gap, and one after settling is staying" do
    turn_on log: true
    record fix("08:00:00", HOME), fix("08:06:00", HOME), fix("12:00:00", WORK), fix("12:06:00", WORK, still: true), fix("19:00:00", WORK)
    assert_equal [ %w[stay 08:00 08:06], %w[gap 08:06 12:00], [ "stay", "12:00", nil ] ], lines
  end

  test "a trip goes by what the phone's motion said, else by speed" do
    turn_on log: true
    morning
    assert_equal "travelling", log.second["activity"]
    call :post, "/v1/daybook/spans", { person: @principal.name, kind: "motion", from: "2026-12-25T15:00:00Z", to: "2026-12-25T18:00:00Z",
                                       spans: [ { activity: "walking", from: "2026-12-25T17:00:00Z", to: "2026-12-25T17:02:00Z" },
                                                { activity: "driving", from: "2026-12-25T17:02:00Z", to: "2026-12-25T17:10:00Z" } ] }
    assert_response :ok
    assert_equal "driving", log.second["activity"]
    assert_in_delta 3400, log.second["distance_m"], 600
  end

  test "workouts and sleep lie alongside, and a stretch reported again is replaced" do
    turn_on log: true
    run = { activity: "running", from: "2026-12-25T18:00:00Z", to: "2026-12-25T18:40:00Z", distance: 6000 }
    report = { person: @principal.name, kind: "workout", from: "2026-12-25T00:00:00Z", to: "2026-12-25T20:00:00Z" }
    2.times { call :post, "/v1/daybook/spans", report.merge(spans: [ run ]) }
    assert_equal [ [ "running", 6000, 40 ] ], log.map { |e| e.values_at("activity", "distance_m", "minutes") }
    call :post, "/v1/daybook/spans", report.merge(spans: [])
    assert_empty log
    call :post, "/v1/daybook/spans", report.merge(person: "tessa", spans: [ run ])
    assert_response :unprocessable_entity
  end

  test "presence: home or away for the house, a named place and how they move for personal" do
    turn_on presence: true, log: true
    morning
    assert_empty facets, "away from where? nowhere is home yet"
    name_place log.first, home: true, name: "Home"
    assert_equal [ [ "location", "household", "away" ] ], facets
    name_place log.last, name: "the office"
    assert_equal [ [ "location", "household", "away" ], [ "location", "personal", "the office" ] ], facets
    assert_equal [ [ "location", "household", "away" ] ], facets(realm: "household")

    record fix("19:58:00", WORK), fix("19:59:00", [ 37.795, -122.403 ], speed: 9)
    assert_equal [ [ "activity", "personal", "travelling" ], [ "location", "household", "away" ] ], facets
    record fix("20:00:00", HOME, still: true)
    assert_equal [ [ "location", "household", "home" ] ], facets
    turn_on presence: false
    assert_empty facets
  end

  test "a trail that arrives late does not say where they are" do
    turn_on presence: true
    record fix("15:00:00", HOME), fix("15:10:00", WORK, speed: 9)
    assert_empty facets
  end

  test "turning presence off leaves what the person said themself" do
    turn_on presence: true
    record fix("19:59:00", HOME, still: true)
    assert_empty facets
    travel 1.minute
    call :post, "/v1/situation", { observations: [ { kind: "location", value: { place: "away" } } ] }
    turn_on presence: false
    assert_equal [ [ "location", "household", "away" ] ], facets
  end

  test "a private place is only ever away, in presence and in the log" do
    turn_on presence: true, log: true
    morning
    name_place log.first, home: true
    name_place log.last, name: "the clinic"
    name_place log.last, private: true
    assert_equal [ [ "location", "household", "away" ] ], facets
    result = ask(reader).result
    assert_equal [ "away", "home" ], result["entries"].filter_map { |e| e["place"] }
    assert_no_match(/clinic|latitude|37\.|122\.|"id"/, result.to_json)
    assert_empty ask(Principal.find_by!(name: "muse"), { "place" => "clinic" }).result["entries"]
    assert_equal "the clinic", log.last["place"], "its person still sees it"
  end

  test "an agent needs a rule of its own, by name" do
    turn_on log: true
    morning
    muse = reader(capability: "*")
    assert_equal "denied", ask(muse).status
    SentinelPolicy.create!(principal: nil, capability: "daybook.read", effect: "allow")
    assert_equal "denied", ask(muse).status, "a rule for every agent is not one for this"
    policy!(muse, "daybook.read", "allow")
    assert_equal "completed", ask(muse).status
    assert_equal "denied", ask(muse, realm: "household").status
    turn_on log: false
    assert_empty ask(muse).result["entries"]
  end

  test "read by place looks through all of it, and otherwise a week" do
    turn_on log: true
    morning
    name_place log.last, name: "Dr. Lin, dentist"
    travel 20.days
    muse = reader
    assert_equal [ "stay" ], ask(muse, { "place" => "DENTIST" }).result["entries"].pluck("kind")
    assert_equal 1, ask(muse).result["entries"].size, "only what is still going on"
    assert_empty ask(muse, { "place" => "%" }).result["entries"]
    assert_equal "failed", ask(muse, { "person" => "nobody" }).status
  end

  test "a person's word stands, and what they took out stays out" do
    turn_on log: true
    morning
    call :patch, "/v1/daybook/entries/#{log.second['id']}", { entry: { activity: "cycling" } }
    assert_response :ok
    call :patch, "/v1/daybook/entries/#{log.first['id']}", { entry: { label: "Mum's", to: "2026-12-25T16:30:00Z" } }
    turn_on log: false
    turn_on log: true
    assert_equal [ %w[stay 15:00 16:30], %w[stay 16:30 17:01], %w[trip 17:01 17:10], [ "stay", "17:10", nil ] ], lines
    assert_equal [ "Mum's", "cycling" ], [ log.first["place"], log.third["activity"] ]

    call :delete, "/v1/daybook/entries/#{log.first['id']}"
    turn_on log: false
    turn_on log: true
    assert_equal %w[16:30 17:01 17:10], log.map { |e| e["from"][11, 5] }
    call :patch, "/v1/daybook/entries/#{log.last['id']}", { entry: { label: "x" } }
    assert_response :unprocessable_entity
  end

  test "deleting the trail leaves the log, whatever comes after" do
    turn_on log: true
    morning
    day = whole
    call :delete, "/v1/locations?from=2026-12-25T00:00:00Z&to=2026-12-25T17:05:00Z", headers: key(elevated: true)
    assert_equal 7, LocationFix.count
    call :post, "/v1/daybook/spans", { person: @principal.name, kind: "motion", from: "2026-12-25T00:00:00Z", to: "2026-12-25T20:00:00Z", spans: [] }
    record fix("19:59:00", WORK)
    assert_equal day, whole

    call :delete, "/v1/locations", headers: key(elevated: true)
    travel 1.hour
    record fix("20:30:00", WORK), fix("20:40:00", WORK)
    assert_equal lines.first(2), day.first(2).map { |e| [ e["kind"], e["from"][11, 5], e["to"][11, 5] ] }
    assert_equal [ %w[stay 17:10 20:00], [ "stay", "20:30", nil ] ], lines.last(2)
  end

  test "deleting it all takes a passkey, and it is not put together again" do
    turn_on log: true
    morning
    call :delete, "/v1/daybook"
    assert_response :forbidden
    call :delete, "/v1/daybook", headers: key(elevated: true)
    assert_operator body["deleted"], :>, 0
    turn_on log: false
    turn_on log: true
    record fix("19:59:00", WORK)
    assert_empty log(to: "2026-12-25T19:00:00Z")
  end

  test "another person cleared as high sees and changes nothing, and an agent has no way in" do
    turn_on log: true
    morning
    tessa = Principal.create!(name: "tessa", kind: "human", max_clearance: "intimate")
    hers = key(tessa, elevated: true)
    entry = log.first
    assert_empty log(headers: hers)
    call :patch, "/v1/daybook/entries/#{entry['id']}", { entry: { label: "x" } }, headers: hers
    assert_response :not_found
    call :patch, "/v1/daybook/places/#{entry.dig('at', 'id')}", { place: { name: "x" } }, headers: hers
    assert_response :not_found
    call :delete, "/v1/daybook", headers: hers
    assert_equal 0, body["deleted"]
    assert_empty as(tessa, realm: "intimate") { Daybook.read({}, requester: tessa)["entries"] }

    _muse, token = agent
    call :get, "/v1/daybook", { from: "2026-12-25", to: "2026-12-26" }, headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
  end
end
