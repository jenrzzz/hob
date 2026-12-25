require "test_helper"

# The app's Overview: the admin home page's numbers as JSON.
class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup do
    native_capabilities!
    @muse, @agent_token = agent("muse")
  end

  test "an empty household answers with nothing in it" do
    get "/v1/dashboard", headers: auth
    assert_response :ok
    assert_equal({ "requests" => 0, "petitions" => 0, "proposals" => [], "frozen" => [] }, body["waiting"])
    assert_equal %w[today 7d 30d], body.dig("usage", "periods").pluck("period")
    assert_empty body.dig("missions", "open")
    assert_empty body.dig("situation", "lines")
  end

  test "what waits, runs, fails and costs" do
    now = Time.current
    usage = Capability.find_by!(name: "hob.usage")
    SentinelRequest.create!(principal: @muse, capability: usage, arguments: {}, surface: "muse", realm: "household", status: "pending")
    @muse.update_columns(capabilities_frozen_at: now, capabilities_freeze_reason: "made up a quote")
    Mission.create!(assignee: @muse, title: "Water the plants", realm: "household")
    Mission.create!(assignee: @muse, title: "Mow", realm: "household").update_columns(status: "failed", error: "rain")
    UsageEvent.record(principal: @principal, surface: "chatelaine", model: "claude-sonnet-5", status: "success", units: { "input_tokens" => 1200 }, cost: 0.42)
    UsageEvent.record(principal: @principal, surface: "chatelaine", model: "claude-sonnet-5", status: "error", units: {}, error: "overloaded")
    check = WardCheck.create!(slug: "exposure", description: "the audit", interval_seconds: 3600, grace_seconds: 600)
    check.update_columns(created_at: 1.day.ago)
    WardFinding.create!(check: check, fingerprint: "f1", level: "fail", subject: "port 22", message: "ssh", first_seen_at: now, last_seen_at: now)
    threat = WardThreat.create!(kind: "cve", title: "CVE in caddy", cve_ids: [ "CVE-2026-10001" ], status: "exposed", assessed_severity: "high",
                                proposals: [ { "id" => "p1", "tier" => 2, "title" => "Upgrade caddy", "state" => "proposed" } ])
    Schedule.create!(name: "morning-brief", cron: "0 7 * * *", assignee: @muse, realm: "household", title: "brief")
    BoardPost.create!(thread_id: "t", thread_slug: "plants", thread_topic: "Plants", realm: "household", body: "on it", sender_agent: @muse, surface: "muse")
    writer = Situation::Writer.new(principal: @principal, surface: "test", clearance: "intimate")
    Situation.observe(person: @principal, observations: [ { "kind" => "location", "value" => { "place" => "the garden" } } ], by: writer)

    get "/v1/dashboard", headers: auth
    assert_response :ok
    assert_equal 1, body.dig("waiting", "requests")
    assert_equal [ { "threat" => threat.id, "about" => "CVE in caddy", "title" => "Upgrade caddy", "tier" => 2 } ], body.dig("waiting", "proposals")
    assert_equal "made up a quote", body.dig("waiting", "frozen", 0, "reason")
    assert_equal [ 1, [ "exposure" ] ], body["ward"].values_at("failing", "stale")
    assert_equal "high", body.dig("threats", 0, "severity")
    today = body.dig("usage", "periods", 0)
    assert_equal [ 2, 1, 0.42, 1200 ], today.values_at("calls", "failed", "cost", "input_tokens")
    assert_equal "overloaded", body.dig("usage", "errors", 0, "error")
    assert_equal({ "pending" => 1 }, body.dig("sentinel", "statuses"))
    assert_equal [ "Water the plants" ], body.dig("missions", "open").pluck("title")
    assert_equal "rain", body.dig("missions", "failed", 0, "error")
    assert_equal "morning-brief", body.dig("schedules", "upcoming", 0, "name")
    assert body.dig("agents", 0, "frozen")
    assert_match(/location: the garden/, body.dig("situation", "lines", 0))
    assert_equal "on it", body.dig("board", 0, "body")
  end

  test "an agent has no dashboard" do
    get "/v1/dashboard", headers: { "Authorization" => "Bearer #{@agent_token}" }
    assert_response :forbidden
  end
end
