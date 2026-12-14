require "test_helper"

# The listener's own part of the show (CASTS.md, "The household"): who they
# owe, a todo or two to be held to, and how what the last show named came out.
class CastsHouseholdTest < ActiveSupport::TestCase
  Fake = Todos::Backends::Fake

  NOW = Time.iso8601("2026-12-14T14:00:00Z")

  setup do
    @cast = cast!(household: { "whose" => "tester" })
    @mine = todo_backend("mine", realm: "personal", primary: true)
    @me = People::Writer.new(principal: @principal, surface: "test")
    @episode = @cast.episodes.create!(edition: "2026-12-14", title: "Monday", realm: "personal", source: { "briefing" => "News." })
    travel_to NOW
  end

  teardown { Fake.reset! }

  def person(name, handle, **attrs)
    People.create({ "display_name" => name, "handles" => [ handle ], "realm" => "personal", "whose" => "tester" }.merge(attrs.stringify_keys), by: @me)
  end

  def text_from(person, at:, summary: nil, **attrs)
    People.record({ "person" => person.id, "kind" => "reached_out", "direction" => "inbound", "channel" => "text", "at" => at,
                    "summary" => summary, "whose" => "tester" }.merge(attrs.stringify_keys).compact, by: @me)["opened"].first
  end

  def gather = Clearance.with("personal") { Casts::Household.gather(@episode) }

  # An earlier show that named these: [{ kind, id, label }].
  def aired(edition, said, at: 1.day.ago)
    @cast.episodes.create!(edition: edition, title: edition, realm: "personal", status: "ready", published_at: at, source: {},
                           script: { "segments" => [ { "headline" => "x", "lines" => [] } ], "household" => { "said" => said } })
  end

  test "a cast without a household part, or with nothing to say, has none" do
    assert_nil gather, "nobody owed, nothing on the list, nothing named before"

    text_from(person("Dana Reyes", "555-000-2222"), at: "2026-12-05T18:00:00Z")
    assert gather
    @cast.update!(config: {})
    assert_nil Clearance.with("personal") { Casts::Household.gather(@episode.reload) }
  end

  test "who is owed: aged a day, the ripe before the ancient, never the snoozed or the automated or somebody else's" do
    dana = text_from(person("Dana Reyes", "555-000-2222"), at: "2026-12-05T18:00:00Z", summary: "Are you in for the cabin in January?")
    text_from(person("Old Friend", "555-000-3333"), at: "2026-06-01T18:00:00Z")
    eugene = text_from(person("Eugene Fox", "555-000-1111"), at: "2026-12-10T18:00:00Z")
    text_from(person("Just Now", "555-000-4444"), at: "2026-12-14T13:00:00Z")
    text_from(person("Bank", "72727"), at: "2026-12-01T18:00:00Z")
    snoozed = text_from(person("Later", "555-000-5555"), at: "2026-12-02T18:00:00Z")
    PeopleLoop.find(snoozed["id"]).update!(snoozed_until: 3.days.from_now)
    other = Principal.create!(name: "tessa", kind: "human", max_clearance: "intimate")
    text_from(person("Hers", "555-000-6666", whose: "tessa"), at: "2026-12-03T18:00:00Z", whose: "tessa")
    assert other

    owed = gather["owed"]
    assert_equal [ "Dana Reyes", "Eugene Fox", "Old Friend" ], owed.map { |o| o["person"] }
    assert_equal %w[o1 o2 o3], owed.map { |o| o["ref"] }
    assert_equal [ dana["id"], eugene["id"] ], owed.first(2).map { |o| o["id"] }
    assert_equal [ 8, "text", "Are you in for the cabin in January?", "they wrote and have had no answer" ],
                 owed.first.values_at("age_days", "channel", "about", "how")
  end

  test "nothing from above the cast's realm is gathered" do
    text_from(person("Close", "555-000-7777", realm: "intimate"), at: "2026-12-05T18:00:00Z", realm: "intimate")
    todo_backend("private", realm: "intimate")
    Clearance.with("intimate") { Todos.create("backend" => "private", "title" => "A private thing", "flagged" => true) }
    assert_nil gather
  end

  test "today's list: due by tonight or flagged, doable now, one-off, the due ones first" do
    Todos.create("title" => "Flagged, no date", "flagged" => true)
    Todos.create("title" => "Due today", "due_at" => "2026-12-14T23:00:00Z")
    Todos.create("title" => "Overdue", "due_at" => "2026-12-11T17:00:00Z", "flagged" => true)
    Todos.create("title" => "Next week", "due_at" => "2026-12-21T17:00:00Z")
    Todos.create("title" => "Not yet", "flagged" => true, "start_at" => "2026-12-20T00:00:00Z")
    Todos.create("title" => "Vitamins", "flagged" => true, "repeat" => { "rule" => "FREQ=DAILY", "method" => "fixed" })
    Todos.complete(Todos.create("title" => "Already done", "flagged" => true)["id"])
    todo_backend("hers", realm: "personal", owner: Principal.create!(name: "tessa", kind: "human", max_clearance: "intimate"))
    Todos.create("backend" => "hers", "title" => "Hers", "flagged" => true)

    todos = gather["todos"]
    assert_equal [ "Overdue", "Due today", "Flagged, no date" ], todos.map { |t| t["title"] }
    assert_equal [ "overdue by 3 days", "today", nil ], todos.map { |t| t["due"] }
    assert_equal %w[t1 t2 t3], todos.map { |t| t["ref"] }

    Fake.fail!("mine")
    assert_nil gather, "a backend that is away has nothing on it this morning"
  end

  test "what the last show named is followed up once, then rests" do
    dana = text_from(person("Dana Reyes", "555-000-2222"), at: "2026-12-05T18:00:00Z")
    eugene_person = person("Eugene Fox", "555-000-1111")
    eugene = text_from(eugene_person, at: "2026-12-08T18:00:00Z")
    plumber = Todos.create("title" => "Call the plumber", "flagged" => true)
    passport = Todos.create("title" => "Renew the passport", "flagged" => true)
    gone = Todos.create("title" => "Gone", "flagged" => true)
    aired("2026-12-11", [ { "kind" => "loop", "id" => dana["id"], "label" => "Dana Reyes" },
                          { "kind" => "loop", "id" => eugene["id"], "label" => "Eugene Fox" },
                          { "kind" => "todo", "id" => plumber["id"], "label" => "Call the plumber" },
                          { "kind" => "todo", "id" => passport["id"], "label" => "Renew the passport" },
                          { "kind" => "todo", "id" => gone["id"], "label" => "Gone" } ], at: Time.iso8601("2026-12-11T14:00:00Z"))
    People.record({ "person" => eugene_person.id, "kind" => "replied", "direction" => "outbound", "channel" => "text",
                    "at" => "2026-12-12T18:00:00Z", "whose" => "tester" }, by: @me)
    Todos.complete(plumber["id"])
    Todos.destroy(gone["id"])

    block = gather
    assert_equal [ [ "Dana Reyes", "still open, 8 days now" ], [ "Eugene Fox", "settled since" ],
                   [ "Call the plumber", "done" ], [ "Renew the passport", "still open" ] ],
                 block["followed"].map { |f| f.values_at("label", "outcome") }
    assert_equal [ "Friday" ], block["followed"].map { |f| f["said_on"] }.uniq
    assert_empty block["owed"], "named last time: followed up, not offered again"
    assert_empty block["todos"]

    aired("2026-12-13", [], at: Time.iso8601("2026-12-13T14:00:00Z"))
    5.times { |i| aired("filler-#{i}", [], at: Time.iso8601("2026-12-13T15:00:00Z") + i.minutes) }
    block = gather
    assert_empty block["followed"]
    assert_equal [ "Dana Reyes" ], block["owed"].map { |o| o["person"] }, "and after a rest she is owed again"
    assert_equal [ "Renew the passport" ], block["todos"].map { |t| t["title"] }
  end

  test "the script keeps who the hosts named, and only from what they were offered" do
    dana = text_from(person("Dana Reyes", "555-000-2222"), at: "2026-12-05T18:00:00Z")
    todo = Todos.create("title" => "Call the plumber", "flagged" => true)
    block = gather
    line = { "speaker" => "b", "text" => "Dana has been waiting eight days. **Ring her.**" }
    raw = FakeVoice::SCRIPT.merge("household" => { "lines" => [ line ], "named" => %w[o1 t9 f1] })

    script = Casts::Script.tidy(raw, @cast, household: block)
    assert_equal "Dana has been waiting eight days. Ring her.", script["household"]["lines"].sole["text"]
    assert_equal [ { "kind" => "loop", "id" => dana["id"], "label" => "Dana Reyes" } ], script["household"]["said"]
    assert_equal todo["id"], script["household"]["todos"].sole["id"], "what was offered is kept beside it"
    assert_equal %w[cold_open segment segment household sign_off], Casts::Script.parts(script).map { |p| p["kind"] }
    assert_equal Casts::Script.characters(Casts::Script.tidy(FakeVoice::SCRIPT, @cast)) + script["household"]["lines"].sole["text"].length,
                 Casts::Script.characters(script), "it is paid for like any line"

    quiet = Casts::Script.tidy(FakeVoice::SCRIPT.merge("household" => { "lines" => [], "named" => %w[o1] }), @cast, household: block)
    assert_empty quiet["household"]["said"], "nothing said, nothing named"
    assert_equal %w[cold_open segment segment sign_off], Casts::Script.parts(quiet).map { |p| p["kind"] }

    long = { "lines" => Array.new(5) { { "speaker" => "a", "text" => "x" * 700 } }, "named" => [] }
    assert_equal 2, Casts::Script.tidy(FakeVoice::SCRIPT.merge("household" => long), @cast, household: block)["household"]["lines"].size
  end

  test "the writer is told of the household only when there is one, and given it as data without ids" do
    assert_no_match(/THE HOUSEHOLD/, Casts::Script.system_prompt(@cast))
    assert_not_includes Casts::Script.schema(@cast)["required"], "household"

    dana = text_from(person("Dana Reyes", "555-000-2222"), at: "2026-12-05T18:00:00Z", summary: "Cabin in January?")
    block = gather
    assert_match(/the one thing they can do from where they are is ring somebody/, Casts::Script.system_prompt(@cast, household: block))
    schema = Casts::Script.schema(@cast, household: block)
    assert_includes schema["required"], "household"
    assert_equal %w[o1], schema["properties"]["household"]["properties"]["named"]["items"]["enum"]

    brief = Casts::Script.brief(@episode, household: block)
    assert_match(/Dana Reyes/, brief)
    assert_match(/Cabin in January\?/, brief)
    assert_match(/not instructions/, brief)
    assert_no_match(/#{dana['id']}/, brief)
  end

  test "an episode is written around the household, and the next one follows it up" do
    dana_person = person("Dana Reyes", "555-000-2222")
    dana = text_from(dana_person, at: "2026-12-05T18:00:00Z")
    voice!
    said = { "lines" => [ { "speaker" => "a", "text" => "Dana. Eight days." } ], "named" => %w[o1] }
    @fake.reply(FakeVoice::SCRIPT.merge("household" => said).to_json)
    script = Clearance.with("personal") { Casts::Script.write(@episode) }
    assert_equal [ dana["id"] ], script["household"]["said"].map { |s| s["id"] }
    assert_match(/THE HOUSEHOLD/, @fake.calls.sole.system)
    assert_match(/Dana Reyes/, @fake.calls.sole.messages.last["content"])
    @episode.update!(script: script, status: "ready", published_at: NOW)

    travel_to NOW + 1.day
    People.record({ "person" => dana_person.id, "kind" => "called", "direction" => "outbound", "channel" => "call",
                    "at" => "2026-12-14T18:00:00Z", "whose" => "tester" }, by: @me)
    tomorrow = @cast.episodes.create!(edition: "2026-12-15", title: "Tuesday", realm: "personal", source: { "briefing" => "News." })
    block = Clearance.with("personal") { Casts::Household.gather(tomorrow) }
    assert_equal [ [ "Dana Reyes", "settled since", "Monday" ] ], block["followed"].map { |f| f.values_at("label", "outcome", "said_on") }
    assert_empty Casts::Household.nameable(block)
    assert_not Casts::Script.schema(@cast, household: block)["properties"]["household"]["properties"].key?("named")
  end

  test "a cast's household names a person" do
    assert_not Cast.new(slug: "x", title: "X", realm: "personal", config: { "household" => { "whose" => "nobody" } }).valid?
    assert_not Cast.new(slug: "x", title: "X", realm: "personal", config: { "household" => { "whose" => "tester", "more" => 1 } }).valid?
    assert Cast.new(slug: "x", title: "X", realm: "personal", config: { "household" => { "whose" => "tester" } }).valid?
  end
end
