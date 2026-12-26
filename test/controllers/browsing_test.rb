require "test_helper"

# The sites a person visits, as their computers' helper reads them out of the
# browser (DAYBOOK.md, "Browsing").
class BrowsingTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 12, 26, 20)
    @phone = bearer(ApiKey.issue!(principal: @principal, surface: "app:Test iPhone", default_clearance: "intimate"))
    @computer = pair("spinyfin")
  end

  def bearer(token) = { "Authorization" => "Bearer #{token}" }

  def set(**settings)
    perform_enqueued_jobs { patch "/v1/daybook", params: settings, headers: @phone, as: :json }
    assert_response :ok, response.body
  end

  def pair(name)
    post "/v1/computers", headers: @phone
    post "/v1/computers/pair", params: { code: body["code"], name: name, platform: "macos" }, as: :json
    bearer(body["token"])
  end

  # What the browser has: [ site, "20:05" ], all of the last week's each time, as the helper sends it.
  def browse(*visits, computer: @computer, browser: "safari", from: 7.days.ago, status: :ok)
    visits = visits.map { |site, at| { site: site, at: at.is_a?(String) ? "2026-12-26T#{at}:30Z" : at.iso8601(3) } }
    post "/v1/computers/browsing", params: { browser: browser, from: from.iso8601(3), to: Time.current.iso8601(3), visits: visits }, headers: computer, as: :json
    assert_response status, response.body
    body
  end

  def wanted
    post "/v1/computers/report", params: {}, headers: @computer, as: :json
    body["browsing"]
  end

  def day
    get "/v1/daybook", params: { from: "2026-12-26T00:00:00Z", to: "2026-12-28T00:00:00Z" }, headers: @phone
    body
  end

  def lines = day["entries"].map { |e| [ e["activity"], e["from"][11, 5], e["to"][11, 5], *e["details"] ] }
  def visits = as(@principal, realm: "intimate") { ActivitySpan.where(kind: "browsing").order(:started_at).pluck(:activity) }

  test "nothing is wanted or kept until both it and the log are on, and then only from then" do
    assert_nil wanted
    set log: true
    assert_nil wanted
    set log: false, browsing: true
    assert_nil wanted
    assert_equal({ "kept" => 0 }, browse([ "example.com", Time.current ]))
    travel 1.hour
    set log: true
    assert_equal({ "from" => "2026-12-26T21:00:00Z", "hidden" => [] }, wanted)
    travel 30.minutes
    browse([ "before.com", "20:30" ], [ "after.com", "21:10" ])
    assert_equal [ "after.com" ], visits

    set log: false
    travel 1.hour
    set log: true
    assert_equal "2026-12-26T22:30:00Z", wanted["from"]
    travel 10.days
    assert_equal 7.days.ago.utc.iso8601, wanted["from"]
  end

  test "visits make a line until fifteen quiet minutes, and only sites are kept" do
    set log: true, browsing: true
    travel 2.hours
    had = [ [ "github.com", "20:05" ], [ "news.example.org", "20:06" ], [ "https://www.GitHub.com/me/secret?q=1", "20:12" ], [ "example.com", "21:00" ] ]
    assert_equal 4, browse(*had)["kept"]
    assert_equal [ [ "browsing in Safari", "20:05", "20:13", "github.com", "news.example.org" ], [ "browsing in Safari", "21:00", "21:01", "example.com" ] ], lines
    ids = day["entries"].pluck("id")
    travel 1.minute
    browse(*had, [ "late.com", "20:20" ])
    assert_equal ids, day["entries"].pluck("id"), "a line that grows is still the same line"
    assert_equal [ "20:21", "21:01" ], lines.map(&:third)
    assert_equal "2026-12-26T22:01:00Z", day["computers"].sole["browsed_at"]

    browse([ "example.org", "20:05" ], browser: "firefox")
    assert_equal 1, lines.count { |line| line.first == "browsing in Firefox" }
    assert_equal 6, visits.size, "one browser says nothing of another's"
  end

  test "the same history again changes nothing, and what is deleted in the browser goes" do
    set log: true, browsing: true
    travel 1.hour
    browse([ "a.com", "20:05" ], [ "b.com", "20:06" ])
    before = as(@principal, realm: "intimate") { ActivitySpan.pluck(:id) }
    browse([ "a.com", "20:05" ], [ "b.com", "20:06" ])
    assert_equal before, as(@principal, realm: "intimate") { ActivitySpan.pluck(:id) }
    browse([ "a.com", "20:05" ])
    assert_equal [ [ "browsing in Safari", "20:05", "20:06", "a.com" ] ], lines
    browse
    assert_empty lines
  end

  test "what the browser no longer tells of, being too old, stays" do
    set log: true, browsing: true
    travel 1.hour
    browse([ "a.com", "20:05" ])
    travel_to Time.utc(2027, 1, 2, 20, 5, 40)
    browse
    assert_equal [ "a.com" ], visits, "the week began part way through that minute"
  end

  test "it is its person's alone" do
    set log: true, browsing: true
    travel 1.hour
    browse([ "a.com", "20:05" ])
    assert_equal %w[intimate intimate], as(@principal, realm: "intimate") { DaybookEntry.pluck(:realm) + ActivitySpan.pluck(:realm) }
    as(@principal, realm: "intimate") do
      assert_empty Daybook.read({}, requester: @principal)["entries"]
      assert_empty Daybook.read({ "activity" => "a.com" }, requester: @principal)["entries"]
      assert_raises(Daybook::Invalid) { Daybook.read({ "kind" => "browsing" }, requester: @principal) }
    end
    assert_not_includes Sentinel::Native::DaybookRead::CAPABILITY.dig("input_schema", "properties", "kind", "enum"), "browsing"
  end

  test "a site never to keep goes from the past with those under it, and the computer is told" do
    set log: true, browsing: true
    travel 1.hour
    had = [ [ "a.com", "20:05" ], [ "mail.secret.com", "20:06" ], [ "notsecret.com", "20:07" ], [ "a.com", "20:40" ], [ "secret.com", "20:41" ] ]
    browse(*had)
    patch "/v1/daybook/entries/#{day['entries'].first['id']}", params: { entry: { activity: "reading" } }, headers: @phone, as: :json
    assert_response :ok
    set hidden_sites: [ "https://www.Secret.com/inbox" ]
    assert_equal [ "secret.com" ], wanted["hidden"]
    expected = [ [ "reading", "20:05", "20:08", "a.com", "notsecret.com" ], [ "browsing in Safari", "20:40", "20:41", "a.com" ] ]
    assert_equal expected, lines
    browse(*had)
    assert_equal expected, lines
    assert_equal %w[a.com notsecret.com a.com], visits

    patch "/v1/daybook", params: { hidden_sites: [ "not a site" ] }, headers: @phone, as: :json
    assert_response :unprocessable_entity
  end

  test "what a person takes out stays out, though the browser still has it" do
    set log: true, browsing: true
    travel 1.hour
    had = [ [ "a.com", "20:05" ], [ "b.com", "20:06" ], [ "c.com", "20:40" ] ]
    browse(*had)
    delete "/v1/daybook/entries/#{day['entries'].first['id']}", headers: @phone
    assert_response :ok
    browse(*had)
    assert_equal [ "c.com" ], visits
    assert_equal 1, lines.size

    ApiKey.find_by(principal: @principal, surface: "app:Test iPhone").update!(elevated_until: 5.minutes.from_now)
    delete "/v1/daybook", params: { from: "2026-12-26T20:30:00Z", to: "2026-12-26T20:50:00Z" }, headers: @phone
    assert_response :ok
    browse(*had, [ "d.com", "20:55" ])
    assert_equal [ "d.com" ], visits
    delete "/v1/daybook", headers: @phone
    browse(*had, [ "d.com", "20:55" ])
    assert_empty visits
  end

  test "it is refused what is not a computer's to say" do
    set log: true, browsing: true
    travel 1.hour
    browse(browser: "brave", status: :unprocessable_entity)
    post "/v1/computers/browsing", params: { browser: "safari", from: 1.hour.ago.iso8601, to: 1.hour.from_now.iso8601, visits: [] }, headers: @computer, as: :json
    assert_response :unprocessable_entity
    post "/v1/computers/browsing", params: {}, headers: @phone, as: :json
    assert_response :unauthorized
    assert_equal 1, browse([ "localhost", "20:05" ], [ "", "20:05" ], [ "a b", "20:06" ])["kept"]
  end

  test "sites, from however they are given" do
    { "Example.com" => "example.com", "https://www.example.com/a?b=c" => "example.com", "http://me:pw@example.com:8080/" => "example.com",
      "sub.example.com." => "sub.example.com", "http://[::1]:3000/" => "[::1]", "two words" => nil, "" => nil, nil => nil }.each do |given, site|
      site.nil? ? assert_nil(Daybook::Browsing.site(given), given.inspect) : assert_equal(site, Daybook::Browsing.site(given))
    end
  end
end
