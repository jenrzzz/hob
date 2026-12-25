require "test_helper"

# Usage and the forge on a person's phone: the same report, calls, missions
# and sessions as the admin pages, under the same rules.
class UsageForgeControllerTest < ActionDispatch::IntegrationTest
  include HobWorld

  setup do
    _, @agent_token = agent("muse")
    @forge = Principal.create!(name: "forge", kind: "worker", max_clearance: "personal")
  end

  def complete(text, operation, **opts)
    Gateway.complete(role: "chat-default", messages: [ user_message(text) ], operation: operation, **opts)
  end

  test "the report has the chart, totals and breakdowns, and narrows by filter and bar" do
    @fake.reply("hi", input_tokens: 1000, output_tokens: 100).refuse
    complete("a", "greet")
    complete("b", "probe")

    get "/v1/usage/report", headers: auth
    assert_response :ok
    assert_equal [ "7d", "operation", "day" ], body.values_at("period", "group", "unit")
    assert_equal [ 2, 1 ], body["stats"].values_at("calls", "refused")
    assert_equal %w[greet probe], body["series"].pluck("key").sort
    assert_equal [ 1010, 100 ], body["stats"].values_at("input_tokens", "output_tokens"), "numbers, not decimals written as text"
    assert_equal 1110, body["breakdowns"].first["rows"].sum { |r| r["tokens"] }
    bar = body["buckets"].last
    assert_equal 2, bar["calls"]
    who = body["breakdowns"].find { |b| b["dim"] == "principal_id" }["rows"]
    assert(who.all? { |r| r["key"].is_a?(String) && r["name"].present? })

    get "/v1/usage/report", params: { operation: "probe", from: bar["from"], to: bar["to"] }, headers: auth
    assert_equal 1, body.dig("stats", "calls")
    assert_match(/probe/, body["label"])
    get "/v1/usage/calls", params: { operation: "greet" }, headers: auth
    assert_equal [ "greet" ], body["calls"].pluck("operation")
    assert_equal "0.0045", body["calls"].sole["cost"].to_s
  end

  test "calls page by cursor, repeating and skipping none as more arrive" do
    at = Time.current.change(usec: 0)
    ids = Array.new(V1::UsageCallsController::PER_PAGE + 3) { UsageEvent.create!(status: "success", model: "m", created_at: at).id.to_s }
    get "/v1/usage/calls", headers: auth
    first = body
    UsageEvent.create!(status: "success", model: "m", created_at: at + 1)
    get "/v1/usage/calls", params: { before: first["next"] }, headers: auth
    assert_not body.key?("next")
    assert_equal ids.reverse, (first["calls"] + body["calls"]).pluck("id")
    get "/v1/usage/calls", params: { before: "junk" }, headers: auth
    assert_response :ok
  end

  test "one call: its prompt, its tool call and the answer, and the calls around it" do
    @fake.call_tool("lookup", { q: "kettle" }, id: "toolu_1")
    result = Completion.new(role: "chat-default", realm: "household", system: "You fetch.", messages: [ user_message("x") ], operation: "ask",
                            tools: [ { name: "lookup", description: "find", input_schema: { type: "object" } } ]).call
    calling = UsageEvent.last
    @fake.reply("y" * (UsageEvent::Detail::CLIP + 5))
    Completion.resume(result.conversation, tool_results: [ { id: "toolu_1", content: "cupboard, top shelf" } ])

    get "/v1/usage/calls/#{calling.id}", headers: auth
    assert_response :ok
    call = body.dig("response", "tool_calls").sole
    assert_equal [ "lookup", { "q" => "kettle" }, "cupboard, top shelf" ], [ call["name"], call["arguments"], call.dig("result", "content", "text") ]
    assert_match(/You fetch\./, body.dig("prompt", "system", "text"))
    assert_equal "x", body.dig("prompt", "messages").last.dig("content", "text")
    assert_equal 2, body["related"].size

    get "/v1/usage/calls/#{UsageEvent.last.id}", headers: auth
    assert_equal 5, body.dig("response", "content", "more")
  end

  test "what a call said stays hidden above the person's clearance, and a dream's always" do
    clearance!("intimate")
    @fake.reply("very private", input_tokens: 1000, output_tokens: 100)
    complete("x", "chat", realm: "intimate", snapshot: "deadbeef")
    event = UsageEvent.last
    @principal.update!(max_clearance: "household")
    get "/v1/usage/calls/#{event.id}", headers: { "Authorization" => "Bearer #{ApiKey.issue!(principal: @principal, surface: 'app:x', default_clearance: 'household')}" }
    assert_response :ok
    assert_match(/above your clearance/, body["response_note"])
    assert_no_match(/very private/, response.body)
    assert_operator body["cost"], :>, 0

    dream = Conversation.create!(kind: "pipeline", title: "dream", surface: "life", realm: "household", taint_realm: "household")
    event = UsageEvent.record(role: "r", status: "success", model: "m", realm: "household", ref: "conversation/#{dream.id}",
                              payload: { request: { messages: [ { role: "user", content: "the sea" } ] }, response: { content: "salt" } })
    assert event.payload
    get "/v1/usage/calls/#{event.id}", headers: auth
    assert_response :ok
    assert_no_match(/salt|the sea/, response.body)
  end

  test "forge: missions, one with its report, and a session's steps a page at a time" do
    mission = Mission.create!(assignee: @forge, title: "Commission: a clock", realm: "personal", payload: { "kind" => "forge.commission", "brief" => "A clock" })
    mission.update_columns(status: "completed", leased_at: 5.minutes.ago, result: { "summary" => "Built", "cost" => 1.5, "pull_request" => "https://example.test/1", "url" => "javascript:x" })
    Mission.create!(assignee: @forge, title: "Water the plants", realm: "household", payload: {})
    lines = [ { "type" => "assistant", "message" => { "content" => [ { "type" => "tool_use", "id" => "t1", "name" => "Bash", "input" => { "command" => "git status" } } ] } },
              { "type" => "user", "message" => { "content" => [ { "type" => "tool_result", "tool_use_id" => "t1", "content" => "clean" } ] } }, { "type" => "mode" } ]
    lines += Array.new(V1::ForgeController::STEPS) { |i| { "type" => "assistant", "message" => { "content" => [ { "type" => "text", "text" => "step #{i}" } ] } } }
    archive = { "format" => 1, "sessions" => [ { "session" => "aaaa1111", "path" => "aaaa1111.jsonl", "jsonl" => lines.map { |l| "#{l.to_json}\n" }.join } ] }
    Trajectories.store!(mission, Forge::Trajectory.gzip(archive.to_json))

    get "/v1/forge", headers: auth
    assert_equal [ "Commission: a clock", "commission", 1.5, 1 ], body["missions"].sole.values_at("title", "kind", "cost", "sessions")
    get "/v1/forge", params: { kind: "upkeep" }, headers: auth
    assert_empty body["missions"]

    get "/v1/forge/#{mission.id}", headers: auth
    assert_equal [ "Built", [ "https://example.test/1" ] ], body.values_at("summary", "links")
    session = "/v1/forge/#{mission.id}/sessions/#{body['first_session']}"
    get session, headers: auth
    assert_equal [ "tool", "git status", "clean" ], body["steps"].first.values_at("kind", "headline", "result")
    assert_equal [ 101, 1, 100 ], body.values_at("total", "skipped", "next")
    get session, params: { from: 100 }, headers: auth
    assert_equal [ 100 ], body["steps"].pluck("index")
    get "#{session}/raw", headers: auth
    assert_equal lines.size, response.body.lines.size

    get "/v1/forge/#{Mission.find_by(title: 'Water the plants').id}", headers: auth
    assert_response :not_found
  end

  test "the dashboard names failed calls and forge work so the app can open them" do
    UsageEvent.create!(status: "error", model: "m", error: "overloaded", created_at: 1.hour.ago)
    Mission.create!(assignee: @forge, title: "Upkeep", realm: "household", payload: { "kind" => "forge.upkeep" })
    get "/v1/dashboard", headers: auth
    assert_kind_of String, body.dig("usage", "errors").sole["id"]
    assert_equal true, body.dig("missions", "open").sole["forge"]
  end

  test "an agent reaches none of it" do
    %w[/v1/usage/report /v1/usage/calls /v1/usage/calls/1 /v1/forge /v1/forge/x].each do |path|
      get path, headers: { "Authorization" => "Bearer #{@agent_token}" }
      assert_response :forbidden, path
    end
  end
end
