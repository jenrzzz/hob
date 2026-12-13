require "test_helper"

# A dream (MELUZINA.md, "Dreams"): a hand-run beat of her life asleep.
class PersonaLifeDreamTest < ActiveSupport::TestCase
  LIFE = { "instruction" => "Write the next beat of her life.", "realm" => "personal",
           "beats" => { "lair" => [ "Down there." ] }, "lane_realms" => { "lair" => "intimate" } }.freeze
  NOW = Time.utc(2026, 12, 12, 15)

  setup do
    @mel = persona("mel")
    @mel.update!(life: LIFE, memory: { "recall" => true, "tools" => true }, tools: { "dose" => true })
    @life = PersonaLife.new(@mel)
  end

  def dream(style, **options)
    PersonaLife::Dream.new(PersonaLife.new(@mel), style: style, now: NOW, rng: Random.new(1), **options)
  end

  def hers(kind)
    Clearance.with("personal") { @life.mine(kind).order(:created_at).to_a }
  end

  test "an early dream is seeded with the day, has only a dream's tools, and what she keeps is a dream" do
    Clearance.with("personal") { @life.write_diary!("misha knocked the ladle into the sink", at: NOW - 3.hours) }
    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "the sink is full of ladles and every one is warm" } } ])
    @fake.reply("the ladles hum")
    report = dream("early").run!

    assert_equal "kept", report.outcome
    assert_equal 1, report.kept
    assert_equal 0, report.narrated
    assert_nil report.dose
    call = @fake.calls.first
    assert_equal %w[dream turn_over shake_off wake recall], call.tools.map { |t| t["name"] }
    assert_match(/You are mel/, call.system)
    assert_match(/this turn is a dream/, call.system)
    refute_match(/next beat of her life/, call.system)
    assert_match(/misha knocked the ladle/, call.messages.last["content"].to_s)

    kept = hers("dream").sole
    assert_equal "the sink is full of ladles and every one is warm", kept.body
    assert_equal "early", kept.source["style"]
    assert_equal hers("diary").map(&:id), kept.source["seeds"]
    log = hers("sleep").sole
    assert_equal "kept", log.source["outcome"]
    refute_match(/ladle/, log.body)
    assert_equal "dream", report.result.conversation.title
    refute_includes report.as_json.to_s, "ladles"
  end

  test "a late dream runs on the night's dose, untold, and her own state is put back" do
    Clearance.with("personal") do
      Memory.remember!(about: @life.entity, author: @life.entity, body: "the honeypot on the old box", realm: "personal",
                       observed_at: NOW - 90.days)
    end
    @fake.reply("it goes where it goes")
    report = dream("late", level: "high").run!

    assert_equal "nothing", report.outcome
    assert_equal "high", report.dose
    call = @fake.calls.first
    assert_match(/as it was kept:\n---\nthe honeypot on the old box/, call.messages.last["content"].to_s)
    assert_match(/How you hold a thought, for now: loosely/, call.system)
    refute_match(/You took a/, call.system)
    assert_equal({}, @mel.reload.dose)
    assert_empty hers("dream")
    assert_equal "nothing kept", hers("sleep").sole.body[/: (.*)\./, 1]
  end

  test "turning over ends a dream and keeps what she kept" do
    @fake.call_tools([ { id: "k0", name: "dream", arguments: { image: "the stairs go down into warm water" } } ])
    @fake.call_tools([ { id: "t0", name: "turn_over", arguments: {} } ])
    @fake.call_tools([ { id: "k9", name: "dream", arguments: { image: "more water" } } ])
    @fake.reply("")
    report = dream("early", seed: "none").run!

    assert_equal "kept", report.outcome
    assert_equal "success", report.as_json["status"], "ending on nothing said is not a refusal"
    assert_equal [ "the stairs go down into warm water" ], hers("dream").map(&:body)
    assert_equal "A dream, early in the night: kept 1.", hers("sleep").sole.body
    assert_match(/the dream is over/, report.result.native.last["content"])
  end

  test "shaking a dream off keeps nothing; waking keeps what she held; a narrated image is counted" do
    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "a corridor of wet doors" } } ])
    @fake.call_tools([ { id: "t1", name: "shake_off", arguments: {} } ])
    @fake.call_tools([ { id: "k2", name: "dream", arguments: { image: "more doors" } } ])
    @fake.reply("")
    report = dream("late", seed: "none").run!

    assert_equal "cut", report.outcome
    assert_equal 0, report.kept
    assert_empty hers("dream")
    assert_match(/the dream is over/, report.result.native.last["content"])

    @fake.call_tools([ { id: "k3", name: "dream", arguments: { image: "I dreamed that the stairs were teeth" } } ])
    @fake.call_tools([ { id: "w1", name: "wake", arguments: {} } ])
    @fake.reply("")
    report = dream("early", seed: "none").run!

    assert_equal "woke", report.outcome
    assert_equal 1, report.kept
    assert_equal 1, report.narrated
    assert_equal [ "I dreamed that the stairs were teeth" ], hers("dream").map(&:body)
  end

  test "awake, a dream gives way to a waking note, says it was dreamed, and cannot be written or replaced" do
    conversation = conversation(realm: "personal")
    scope = Memory::Scope.build(personas: [ @mel ], conversation: conversation)
    tools = Memory::Tools.new(scope)
    dreamt, noted = Clearance.with("personal") do
      [ Memory.remember!(about: @life.entity, author: @life.entity, kind: "dream", body: "the ladle decides everything", realm: "personal",
                         observed_at: 3.days.ago),
        Memory.remember!(about: @life.entity, author: @life.entity, body: "the ladle decides everything", realm: "personal") ]
    end

    Clearance.with("personal") do
      awake = Memory.recall(query: "ladle decides", author: @life.entity).map { |hit| hit.observation.id }
      assert_equal [ noted.id, dreamt.id ], awake
      asleep = Memory.recall(query: "ladle decides", author: @life.entity, asleep: true).map { |hit| hit.observation.id }
      assert_equal [ dreamt.id, noted.id ], asleep
      assert_match(/\(dream; Mel dreamed it, asleep, 3d ago\)/, Memory.line(dreamt))

      listed = JSON.parse(tools.execute({ "name" => "recall", "arguments" => { "kind" => "dream" } }).content)["observations"]
      assert_equal [ dreamt.id ], listed.map { |o| o["id"] }, "asked for by kind, her dreams are read plainly"
      mixed = Memory.recall(query: "ladle decides", author: @life.entity, kind: "dream")
      plain = Memory.recall(query: "ladle decides", author: @life.entity, kind: "note").first.score
      assert_in_delta plain, mixed.first.score, 0.02, "full weight, but for its age"
      assert tools.execute({ "name" => "recall", "arguments" => {} }).error

      refused = tools.execute({ "name" => "remember", "arguments" => { "body" => "ladles decide nothing", "replaces" => [ dreamt.id ] } })
      assert refused.error
      assert_match(/is a dream/, refused.content)
      kept = JSON.parse(tools.execute({ "name" => "remember", "arguments" => { "body" => "a note i call a dream", "kind" => "dream" } }).content)
      assert_equal "note", kept["kind"]
    end
    assert_equal %w[recall], Memory::Tools.new(scope, asleep: true).defs.map { |d| d["name"] }
  end

  test "a dream runs only at a realm her life is kept at" do
    assert_raises(PersonaLife::Invalid) { dream("early", realm: "household") }
    assert_raises(PersonaLife::Invalid) { dream("nap") }
    @fake.reply("")
    assert_equal "intimate", dream("late", seed: "none", realm: "intimate").run!.realm
  end

  test "what a dream reached for in her archive is cited beside what it recalled" do
    ModelRole.create!(role: "embedding", chain: [ { "provider" => "backup", "model" => "embed-test" } ])
    Records.create_collection({ "name" => "archive", "key" => "chunk", "description" => "DM chunks", "realm" => "personal",
                                "embed" => "text" }, owner: @principal)
    Records.put_many({ "collection" => "archive", "records" => [ { "data" => { "chunk" => "c1", "text" => "cat kitten purring" } } ] },
                     by: Records::Writer.new(principal: @principal, surface: "import"))
    @mel.update!(tools: { "dose" => true, "corpora" => [ { "tool" => "recall_archive", "collection" => "archive" } ] })
    @fake.call_tools([ { id: "a1", name: "recall_archive", arguments: { query: "cat kitten" } } ])
    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "the kitten is the size of the room" } } ])
    @fake.reply("")
    report = dream("late", seed: "none").run!

    assert_equal 1, report.reached
    assert_equal [ "recall_archive/c1" ], hers("dream").sole.source["reached"]
    assert_equal [ "recall_archive/c1" ], hers("sleep").sole.source["reached"]
  end
end
