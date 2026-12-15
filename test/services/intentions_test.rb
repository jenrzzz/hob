require "test_helper"

# Intentions (INTENTIONS.md): a person's weekly promise, the witnesses who
# report its number, and the rule that terms get harder at once and easier
# only after a week.
class IntentionsTest < ActiveSupport::TestCase
  WEDNESDAY = Time.utc(2026, 12, 16, 12)     # the week of Monday 2026-12-14
  KAT = { "name" => "kat-hours", "title" => "Less KAT", "direction" => "at_most", "threshold" => 10, "unit" => "hours",
          "measure" => "Hours of KAT sittings, Monday to Sunday", "stake" => 50, "reward" => "A record from the list",
          "witnesses" => %w[skipsy marley], "realm" => "household" }.freeze

  setup do
    travel_to WEDNESDAY
    native_capabilities!
    @skipsy, = agent("skipsy", clearance: "personal")
    @marley, = agent("marley")
    @sent = []
    Notify.transport = ->(url, title, body, *) { @sent << [ url, title, body ]; "200" }
  end

  teardown { Notify.transport = nil }

  def set(attrs = {}, by: @principal, **more)
    Intentions.set(KAT.merge(attrs).merge(more.stringify_keys), by: by)
  end

  def change(attrs)
    Intentions.set(attrs.merge("name" => "kat-hours"), by: @principal)
  end

  def judge(value, by: @skipsy, evidence: "kat.activity, seven days summed", **more)
    Intentions.verdict({ "intention" => "kat-hours", "value" => value, "evidence" => evidence }.merge(more.stringify_keys), by: by)
  end

  test "a new intention is first judged for the next full week, unless it says this one" do
    made = set
    assert made["created"]
    assert_equal [ "2026-12-21", false, "tester", %w[marley skipsy] ],
                 made["intention"].values_at("starts_on", "judged_this_week", "whose", "witnesses")
    assert_equal [ 10.0, 50.0, "USD" ], made["intention"].values_at("threshold", "stake", "currency")

    assert set(name: "runs", starts_on: "2026-12-14")["intention"]["judged_this_week"]
    assert_raises(Intentions::Invalid) { set(name: "late", starts_on: "2026-12-07") }
    assert_raises(Intentions::Invalid) { set(name: "odd", starts_on: "2026-12-22") }
  end

  test "someone else must watch, and must be able to see it" do
    assert_match(/needs witnesses/, assert_raises(Intentions::Invalid) { set(witnesses: []) }.message)
    assert_match(/own witness/, assert_raises(Intentions::Invalid) { set(witnesses: %w[tester skipsy]) }.message)
    assert_match(/no principal nobody/, assert_raises(Intentions::Invalid) { set(witnesses: %w[nobody]) }.message)
    error = assert_raises(Intentions::Invalid) { set(realm: "personal") }
    assert_match(/marley is cleared for household and could not see a personal intention/, error.message)
    assert_match(/not a person/, assert_raises(Intentions::Invalid) { set(by: @skipsy) }.message)
  end

  test "harder terms are in force this week; easier ones wait for the Monday at least seven days out" do
    set(starts_on: "2026-12-14")
    harder = change("threshold" => 8, "stake" => 75)
    assert_equal({ "threshold" => "2026-12-14", "stake" => "2026-12-14" }, harder["in_force"])
    assert_equal [ 8.0, 75.0, nil ], harder["intention"].values_at("threshold", "stake", "pending")

    easier = change("threshold" => 20, "stake" => 5, "witnesses" => %w[skipsy], "measure" => "Whatever I say")
    assert_equal %w[2026-12-28], easier["in_force"].values.uniq
    assert_equal [ 8.0, 75.0, %w[marley skipsy] ], easier["intention"].values_at("threshold", "stake", "witnesses")
    assert_equal [ { "threshold" => 20.0, "stake" => 5.0, "witnesses" => %w[skipsy], "measure" => "Whatever I say",
                     "in_force_from" => "2026-12-28" } ], easier["intention"]["pending"]

    intention = Intention.sole
    assert_equal 8, intention.terms_for(Date.new(2026, 12, 21))["threshold"]
    assert_equal 20, intention.terms_for(Date.new(2026, 12, 28))["threshold"]
  end

  test "the latest word on a term replaces what was waiting, and saying the terms in force again cancels it" do
    set(starts_on: "2026-12-14")
    change("threshold" => 20)
    assert_equal [ { "threshold" => 15.0, "in_force_from" => "2026-12-28" } ], change("threshold" => 15)["intention"]["pending"]
    back = change("threshold" => 10)
    assert_equal [ {}, nil ], [ back["in_force"], back["intention"]["pending"] ]
    assert_empty Intention.sole.amendments
  end

  test "at_least reads the other way, and a turned direction always waits, its line with it" do
    set(name: "runs", direction: "at_least", threshold: 3, unit: "runs", starts_on: "2026-12-14")
    runs = ->(attrs) { Intentions.set(attrs.merge("name" => "runs"), by: @principal) }
    assert_equal "2026-12-14", runs.("threshold" => 4)["in_force"]["threshold"]
    assert_equal "2026-12-28", runs.("threshold" => 2)["in_force"]["threshold"]
    turned = runs.("direction" => "at_most", "threshold" => 1)
    assert_equal({ "direction" => "2026-12-28", "threshold" => "2026-12-28" }, turned["in_force"])
  end

  test "an intention ends no sooner than a loosening would land, and its realm and start are fixed" do
    set(starts_on: "2026-12-14")
    assert_match(/no sooner than 2026-12-28/, assert_raises(Intentions::Invalid) { change("ends_on" => "2026-12-21") }.message)
    assert_equal "2026-12-28", change("ends_on" => "2026-12-28")["intention"]["ends_on"]
    assert_nil change("ends_on" => nil)["intention"]["ends_on"]
    assert_match(/needs a witness/, assert_raises(Intentions::Invalid) { change("witnesses" => []) }.message)
    assert_raises(Intentions::Invalid) { change("realm" => "personal") }
    assert_raises(Intentions::Invalid) { change("starts_on" => "2026-12-21") }
    assert_equal "Fewer nights on KAT", change("title" => "Fewer nights on KAT", "starts_on" => "2026-12-14")["intention"]["title"]
  end

  test "a witness reports last week's number and hob decides; the person and the other witness hear" do
    set(starts_on: "2026-12-14")
    @principal.update!(channel: "https://ntfy.example/jenner")
    @marley.update!(channel: "https://ntfy.example/marley")
    @skipsy.update!(channel: "https://ntfy.example/skipsy")
    assert_match(/not judged for the week of 2026-12-07/, assert_raises(Intentions::Invalid) { judge(4) }.message)
    assert_match(/is not over/, assert_raises(Intentions::Invalid) { judge(4, week: "2026-12-14") }.message)

    travel_to Time.utc(2026, 12, 21, 9)
    other, = agent("muse")
    assert_match(/muse is not a witness/, assert_raises(Intentions::Invalid) { judge(4, by: other) }.message)
    assert_match(/evidence is required/, assert_raises(Intentions::Invalid) { judge(4, evidence: " ") }.message)

    verdict = judge(12.5)["verdict"]
    assert_equal [ "2026-12-14", "2026-12-20", 12.5, "broken", 50.0, "logged", "skipsy" ],
                 verdict.values_at("week", "week_ends", "value", "outcome", "stake_owed", "stake_state", "judged_by")
    assert_equal %w[https://ntfy.example/jenner https://ntfy.example/marley], @sent.map(&:first).sort
    assert_equal "hob: tester, broken", @sent.first[1]
    assert_equal "Less KAT: broken. 12.5 hours (at most 10 hours). 50 USD is owed (logged, not paid).", @sent.first[2]

    assert_match(/already judged/, assert_raises(Intentions::Invalid) { judge(3, by: @marley) }.message)
    listed = Intentions.list["intentions"].sole
    assert_equal [ false, [ "broken" ] ], [ listed["due"], listed["verdicts"].map { |v| v["outcome"] } ]
  end

  test "at the line is kept, and a week nobody could measure costs nothing" do
    set(starts_on: "2026-12-14")
    set(name: "pages", title: "Read", direction: "at_least", threshold: 100, unit: "pages", starts_on: "2026-12-14", stake: 20)
    travel_to Time.utc(2026, 12, 21, 9)
    assert Intentions.list["intentions"].all? { |i| i["due"] }

    kept = judge(10)["verdict"]
    assert_equal [ "kept", 0.0, "none" ], kept.values_at("outcome", "stake_owed", "stake_state")
    unmeasured = judge(nil, intention: "pages", evidence: "The reading log was unreachable all morning")["verdict"]
    assert_equal [ "unmeasured", nil, 0.0, "none" ], unmeasured.values_at("outcome", "value", "stake_owed", "stake_state")
    assert_raises(Intentions::Invalid) { Intentions.verdict({ "intention" => "pages", "evidence" => "x" }, by: @skipsy) }
  end

  test "a week is judged by the terms it was lived under, whenever they were changed" do
    set(starts_on: "2026-12-14")
    change("threshold" => 20)                      # asked Wednesday the 16th: in force from the 28th

    travel_to Time.utc(2026, 12, 21, 9)
    change("stake" => 100)                         # harder, from the week of the 21st: not the week being judged
    first = judge(15)["verdict"]
    assert_equal [ "broken", 10.0, 50.0 ], first.values_at("outcome", "threshold", "stake_owed")

    travel_to Time.utc(2026, 12, 28, 9)
    assert_equal [ "broken", 10.0, 100.0 ], judge(15)["verdict"].values_at("outcome", "threshold", "stake_owed")

    travel_to Time.utc(2027, 1, 4, 9)
    assert_equal [ "kept", 20.0 ], judge(15)["verdict"].values_at("outcome", "threshold")
    intention = Intention.sole
    assert_equal [ 20, 100, [] ], [ intention.threshold, intention.stake, intention.amendments ]
  end

  test "an ended intention is no longer judged, and leaves the list a week later" do
    set(starts_on: "2026-12-14", ends_on: "2026-12-28")
    travel_to Time.utc(2026, 12, 28, 9)
    assert_equal true, Intentions.list["intentions"].sole["due"]      # the week of the 21st was its last
    travel_to Time.utc(2027, 1, 4, 9)
    assert_empty Intentions.list["intentions"]
    assert_equal 1, Intentions.list("ended" => true)["intentions"].size
    assert_match(/not judged/, assert_raises(Intentions::Invalid) { judge(1) }.message)
  end

  test "a personal intention is out of a household agent's sight" do
    set(realm: "personal", witnesses: %w[skipsy])
    assert_empty as(@marley, realm: "household") { Intentions.list["intentions"] }
    assert_equal 1, as(@skipsy, realm: "personal") { Intentions.list["intentions"] }.size
  end

  test "watch! queues the judging for an agent every Monday, and running it again retimes the same schedule" do
    schedule = Intentions.watch!(judge: @skipsy)
    assert_equal [ "intentions.weekly", @skipsy, "0 8 * * 1", Time.utc(2026, 12, 21, 8) ],
                 [ schedule.name, schedule.assignee, schedule.cron, schedule.next_fire_at ]
    assert_equal schedule.id, Intentions.watch!(judge: @marley, cron: "0 9 * * 1").id
    assert_equal [ @marley, "0 9 * * 1" ], Schedule.sole.then { |s| [ s.assignee, s.cron ] }

    travel_to Time.utc(2026, 12, 21, 9, 1)
    mission = Schedule.tick!.sole.last
    assert_equal [ @marley, "household" ], [ mission.assignee, mission.realm ]
    assert_match(/you only measure/, mission.brief)
  end

  # -- through the sentinel, and as a person's own tools ------------------------

  test "sync! registers three capabilities; only a person may approve setting one" do
    caps = Capability.where("name LIKE 'intentions.%'").index_by(&:name)
    assert_equal %w[intentions.list intentions.set intentions.verdict], caps.keys.sort
    assert_equal %w[intentions.set], caps.values.select(&:requires_person?).map(&:name)
    assert_equal Intentions::SET_ATTRIBUTES.sort, caps["intentions.set"].input_schema["properties"].keys.sort
    assert_equal Intentions::VERDICT_ATTRIBUTES.sort, caps["intentions.verdict"].input_schema["properties"].keys.sort
    assert_equal Intentions::LIST_FILTERS.sort, caps["intentions.list"].input_schema["properties"].keys.sort
  end

  test "an agent's proposal waits for a person and becomes theirs; a witness agent's verdict goes straight in" do
    policy!(@skipsy, "intentions.*", "allow")
    submit = lambda do |capability, arguments|
      as(@skipsy, realm: "household") { Sentinel.submit!(agent: @skipsy, capability: capability, arguments: arguments, reason: "he asked") }
    end

    request = submit.("intentions.set", KAT.merge("starts_on" => "2026-12-14"))
    assert_equal [ "pending", "escalate" ], [ request.status, request.decision ]
    Sentinel.decide!(request, decision: "allow", decider: @principal)
    assert_equal "completed", request.status, request.error.to_s
    assert_equal @principal, Intention.sole.principal

    travel_to Time.utc(2026, 12, 21, 9)
    request = submit.("intentions.verdict", "intention" => "kat-hours", "value" => 9, "evidence" => "kat.activity, summed")
    assert_equal "completed", request.status, request.error.to_s
    assert_equal [ "kept", request.id ], [ request.result.dig("verdict", "outcome"), IntentionVerdict.sole.sentinel_request_id ]
    assert_equal "due", submit.("intentions.list", {}).result["intentions"].sole.keys.find { |k| k == "due" }
  end

  test "a person sets their own through MCP with nobody to ask" do
    result = as(@principal, realm: "household") { Mcp.call("intentions_set", KAT.except("realm")) }
    assert_equal [ true, "household", "tester" ], [ result["created"], *result["intention"].values_at("realm", "whose") ]
    error = assert_raises(Intentions::Invalid) do
      as(@principal, realm: "household") { Mcp.call("intentions_verdict", "intention" => "kat-hours", "value" => 1, "evidence" => "I say so") }
    end
    assert_match(/not judged|not a witness/, error.message)
  end
end
