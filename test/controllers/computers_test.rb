require "test_helper"

# The computers that report which app is in front (DAYBOOK.md, "Computers").
class ComputersTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 12, 26, 20)
    @phone = bearer(ApiKey.issue!(principal: @principal, surface: "app:Test iPhone", default_clearance: "intimate"))
  end

  def bearer(token) = { "Authorization" => "Bearer #{token}" }

  def set(**settings)
    perform_enqueued_jobs { patch "/v1/daybook", params: settings, headers: @phone, as: :json }
    assert_response :ok, response.body
  end

  def invite
    post "/v1/computers", headers: @phone
    assert_response :created, response.body
    body["code"]
  end

  def pair(name = "shootaround", code: invite, platform: "windows")
    post "/v1/computers/pair", params: { code: code, name: name, platform: platform }, as: :json
    bearer(body["token"])
  end

  # What was in front: [ app, minutes ], one after another, up to now.
  def use(computer, *apps, front: apps.last&.first, status: :ok)
    from = at = Time.current
    spans = apps.filter_map do |app, minutes|
      began = at
      at += minutes.minutes
      { activity: app, from: began.iso8601(3), to: at.iso8601(3) } if app
    end
    travel_to at
    post "/v1/computers/report", params: { from: from.iso8601(3), to: at.iso8601(3), spans: spans, front: front }, headers: computer, as: :json
    assert_response status, response.body
    body
  end

  def day
    get "/v1/daybook", params: { from: "2026-12-26T00:00:00Z", to: "2026-12-28T00:00:00Z" }, headers: @phone
    body
  end

  def lines = day["entries"].map { |e| [ e["activity"], e["from"][11, 5], e["to"][11, 5], *e["details"] ] }

  def facets
    as(@principal, realm: "personal") { Situation.get({ "person" => @principal.name })["people"].sole["facets"] }.reject { |f| f["stale"] }
      .map { |f| f["value"].values_at("app", "machine") }
  end

  test "a code pairs one computer, once, and its token only reports" do
    code = invite
    assert_match(/\A[2-9A-Z]{4}-[2-9A-Z]{4}\z/, code)
    computer = pair(code: code.downcase.delete("-"))
    assert_response :created
    assert_equal [ "shootaround" ], day["computers"].pluck("name")

    pair("again", code: code)
    assert_response :unprocessable_entity
    late = invite
    travel 16.minutes
    pair("late", code: late)
    assert_response :unprocessable_entity

    %w[/v1/daybook /v1/locations /v1/dashboard].each do |path|
      get path, headers: computer
      assert_response :unauthorized
    end
    post "/v1/computers/report", params: {}, headers: @phone, as: :json
    assert_response :unauthorized
  end

  test "it is told whether to report, and nothing is kept until something is on" do
    computer = pair
    assert_equal({ "wanted" => false, "hidden" => [], "browsing" => nil }, use(computer, [ "Firefox", 5 ]))
    assert_equal 0, as(@principal, realm: "intimate") { ActivitySpan.count }
    set presence: true
    post "/v1/computers/report", params: {}, headers: computer, as: :json
    assert body["wanted"]
    use(computer, [ "Firefox", 1 ])
    assert_equal [ [ "Firefox", "shootaround" ] ], facets
    assert_equal 0, as(@principal, realm: "intimate") { ActivitySpan.count }, "presence is not the log"
  end

  test "minutes in each app make one line until fifteen quiet minutes" do
    set log: true
    computer = pair
    30.times { use(computer, [ "Code", 1 ]) }
    id = day["entries"].sole["id"]
    use(computer, [ "Firefox", 5 ], [ nil, 10 ], [ "Code", 3 ])
    assert_equal [ [ "using shootaround", "20:00", "20:48", "Code 33 min", "Firefox 5 min" ] ], lines
    assert_equal id, day["entries"].sole["id"], "a line that grows is still the same line"
    assert_operator as(@principal, realm: "intimate") { ActivitySpan.count }, :<, 8
    assert_empty facets, "the log is not presence"
    use(computer, [ nil, 20 ], [ "Code", 2 ])
    assert_equal [ "20:00", "21:08" ], lines.map(&:second)
  end

  test "the same report twice is one report" do
    set log: true
    computer = pair
    from = Time.current
    travel 10.minutes
    report = { from: from.iso8601(3), to: Time.current.iso8601(3), front: "Code", spans: [ { activity: "Code", from: from.iso8601(3), to: Time.current.iso8601(3) } ] }
    2.times { post "/v1/computers/report", params: report, headers: computer, as: :json }
    assert_equal [ [ "using shootaround", "20:00", "20:10", "Code 10 min" ] ], lines
  end

  test "Brave is never recorded, whatever is sent" do
    set log: true, presence: true
    computer = pair
    use(computer, [ "Code", 5 ], [ "Brave Browser", 5 ])
    assert_equal [ [ "using shootaround", "20:00", "20:05", "Code 5 min" ] ], lines
    assert_empty facets
    assert_equal %w[Code], as(@principal, realm: "intimate") { ActivitySpan.distinct.pluck(:activity) }
  end

  test "hiding an app takes it out of the past, and tells the computer" do
    set log: true, presence: true
    computer = pair
    use(computer, [ "Code", 5 ], [ "Secret App", 10 ])
    patch "/v1/daybook/entries/#{day['entries'].sole['id']}", params: { entry: { activity: "work" } }, headers: @phone, as: :json
    use(computer, [ nil, 20 ], [ "Code", 5 ], [ "Secret App", 10 ])
    assert_equal [ [ "Secret App", "shootaround" ] ], facets
    set hidden_apps: [ "secret app" ]
    assert_equal [ [ "work", "20:00", "20:15", "Code 5 min" ], [ "using shootaround", "20:35", "20:40", "Code 5 min" ] ], lines
    assert_empty facets
    assert_equal [ "secret app" ], use(computer, [ "Secret App", 5 ])["hidden"]
    assert_equal 2, lines.size
    assert_empty facets
  end

  test "two computers keep their own lines, and one falling idle does not end the other" do
    set log: true, presence: true
    desk = pair
    laptop = pair("spinyfin", platform: "macos")
    use(desk, [ "Code", 30 ])
    travel(-20.minutes)
    use(laptop, [ "Safari", 20 ])
    assert_equal [ [ "Safari", "spinyfin" ] ], facets
    use(desk, [ nil, 1 ], front: nil)
    assert_equal [ [ "Safari", "spinyfin" ] ], facets
    use(laptop, [ nil, 1 ], front: nil)
    assert_empty facets

    line = day["entries"].find { |e| e["activity"] == "using shootaround" }
    delete "/v1/daybook/entries/#{line['id']}", headers: @phone
    assert_response :ok
    use(laptop, [ "Safari", 1 ])
    assert_equal [ "using spinyfin" ], lines.map(&:first)
  end

  test "a late report is not presence, and a wrong clock is refused" do
    set log: true, presence: true
    computer = pair
    from = Time.current
    travel 3.hours
    late = { from: from.iso8601, to: (from + 1.hour).iso8601, front: "Code", spans: [ { activity: "Code", from: from.iso8601, to: (from + 1.hour).iso8601 } ] }
    post "/v1/computers/report", params: late, headers: computer, as: :json
    assert_empty facets
    assert_equal 1, lines.size
    post "/v1/computers/report", params: late.merge(to: 1.hour.from_now.iso8601), headers: computer, as: :json
    assert_response :unprocessable_entity
  end

  test "removed, it can say no more, and only its person can remove it" do
    set presence: true
    computer = pair
    use(computer, [ "Code", 1 ])
    id = day["computers"].sole["id"]
    other = Principal.create!(name: "other-person", kind: "human", max_clearance: "intimate")
    delete "/v1/computers/#{id}", headers: bearer(ApiKey.issue!(principal: other, surface: "app:x", default_clearance: "intimate"))
    assert_response :not_found
    delete "/v1/computers/#{id}", headers: @phone
    assert_response :ok
    assert_empty facets
    use(computer, [ "Code", 1 ], status: :unauthorized)
  end

  test "deleting the log takes the apps with it" do
    set log: true
    computer = pair
    use(computer, [ "Code", 5 ])
    ApiKey.find_by(principal: @principal, surface: "app:Test iPhone").update!(elevated_until: 5.minutes.from_now)
    delete "/v1/daybook", headers: @phone
    assert_response :ok
    assert_equal 0, as(@principal, realm: "intimate") { ActivitySpan.count }
    assert_empty lines
  end

  test "an agent's key cannot add a computer, and the helper is there to install" do
    agent = Principal.create!(name: "some-agent", kind: "agent", max_clearance: "personal")
    post "/v1/computers", headers: bearer(ApiKey.issue!(principal: agent, surface: "mcp", default_clearance: "personal"))
    assert_response :forbidden
    DeskController::FILES.each_key do |file|
      get "/desk/#{file}"
      assert_response :ok
      assert_not_includes response.body, "__HOB_URL__"
    end
    get "/desk/config.json"
    assert_response :not_found
  end
end
