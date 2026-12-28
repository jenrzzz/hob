require "test_helper"

class AssemblyPipelineTest < ActiveSupport::TestCase
  def assemble(**opts)
    convo = opts.delete(:conversation) || conversation
    Assembly::Pipeline.new(conversation: convo, head: opts.delete(:head), **opts).assemble
  end

  test "context blocks render stable first, volatile last, and honour budgets" do
    result = assemble(context: [
      { "name" => "recent", "body" => "r" * 100, "volatile" => true },
      { "name" => "recipe", "body" => { "title" => "Soup" } },
      { "name" => "plan", "body" => "p" * 400, "budget" => 10 }
    ])

    system = result.system
    assert_operator system.index("### recipe"), :<, system.index("### plan")
    assert_operator system.index("### plan"), :<, system.index("### recent")
    assert_includes system, '"title": "Soup"'
    assert_includes system, "[truncated]"

    stage = result.snapshot.assembled["stages"].find { |s| s["name"] == "scenario" }
    assert_equal %w[recipe plan recent], stage["blocks"].map { |b| b["name"] }
    assert_equal [ false, true, false ], stage["blocks"].map { |b| b["truncated"] }
    assert_equal [ false, false, true ], stage["blocks"].map { |b| b["volatile"] }
  end

  test "a bare string or hash context still works" do
    assert_equal "## Context\n\non screen", assemble(context: "on screen").system
    assert_includes assemble(context: { "recipe" => "Soup" }).system, "\"recipe\": \"Soup\""
    assert_nil assemble(context: nil).snapshot.assembled["stages"].find { |s| s["name"] == "scenario" }
  end

  test "the system text is what stays the same, then what changes, and says where the first part ends" do
    stable = assemble(context: [ { "name" => "plan", "body" => "Monday: soup" } ], personas: [ persona("saffron") ])
    assert_equal "You are saffron.\n\n## Context\n\n### plan\n\nMonday: soup", stable.system
    assert_equal stable.system.length, stable.stable, "a context that does not change is part of the stable prefix"
    assert_equal [ { "text" => stable.system, "cache" => true } ], stable.system_blocks

    mixed = assemble(context: [ { "name" => "now playing", "body" => "track nine", "volatile" => true },
                                { "name" => "plan", "body" => "Monday: soup" } ], personas: [ persona("maggie") ])
    assert_equal "You are maggie.\n\n## Context\n\n### plan\n\nMonday: soup\n\n### now playing\n\ntrack nine", mixed.system
    assert_equal "You are maggie.", mixed.system[0, mixed.stable], "a context with a volatile block is said whole, after what is stable"
    assert_equal [ { "text" => "You are maggie.", "cache" => true },
                   { "text" => "\n\n## Context\n\n### plan\n\nMonday: soup\n\n### now playing\n\ntrack nine" } ], mixed.system_blocks
    assert_equal mixed.system, mixed.system_blocks.sum("") { |block| block["text"] }
    assert_equal mixed.stable, mixed.snapshot.assembled["stable"]

    bare = assemble(context: [ { "name" => "now playing", "body" => "track nine", "volatile" => true } ])
    assert_equal bare.system, bare.system_blocks, "nothing stable: the text, unmarked"
  end

  test "recall follows history; a preset that orders it before history keeps it in the system text, after what is stable" do
    robyn = persona("robyn")
    robyn.update!(memory: { "recall" => true, "own" => true })
    convo = conversation
    Memory.remember!(about: "persona:robyn", author: robyn.memory_entity, realm: "personal", body: "soup night: garlic, always")
    head = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "soup and garlic?")
    scope = Memory::Scope.build(personas: [ robyn ], conversation: convo)

    result = assemble(conversation: convo, head: head, personas: [ robyn ], memory: scope, instruction: "Answer.")
    assert_equal "You are robyn.", result.system
    assert_equal [ "soup and garlic?", "## What you remember", "Answer." ], result.messages.map { |m| m["content"][/\A.*$/] }
    assert_equal [ true, nil, nil ], result.messages.map { |m| m["cache"] }, "his line still ends the cached prefix"
    assert_equal %w[persona history memory instruction], result.snapshot.assembled["stages"].map { |s| s["name"] }

    old = Preset.create!(key: "before", name: "Before", stages: %w[persona history instruction].map { |n| { "name" => n, "enabled" => true } })
    assert_equal %w[persona history memory instruction],
                 assemble(conversation: convo, head: head, personas: [ robyn ], memory: scope, preset: old, instruction: "Answer.")
                   .snapshot.assembled["stages"].map { |s| s["name"] }, "a preset that never named the stage gets it after history"

    first = Preset.create!(key: "first", name: "First", stages: %w[persona memory history].map { |n| { "name" => n, "enabled" => true } })
    result = assemble(conversation: convo, head: head, personas: [ robyn ], memory: scope, preset: first)
    assert_match(/\AYou are robyn\.\n\n## What you remember/, result.system)
    assert_equal "You are robyn.", result.system[0, result.stable]
    assert_equal [ "soup and garlic?" ], result.messages.map { |m| m["content"] }
  end

  test "the stage budget drops volatile blocks first" do
    preset = Preset.create!(key: "tight", name: "Tight", stages: [ { "name" => "scenario", "enabled" => true, "budget" => 30 } ])
    result = assemble(preset: preset, context: [
      { "name" => "hot", "body" => "h" * 100, "volatile" => true },
      { "name" => "stable", "body" => "s" * 80 }
    ])
    assert_includes result.system, "### stable"
    refute_includes result.system, "### hot"
  end

  test "a block left out for the budget is named in the snapshot and the log, never dropped quietly" do
    preset = Preset.create!(key: "tight", name: "Tight", stages: [ { "name" => "scenario", "enabled" => true, "budget" => 30 } ])
    logged = StringIO.new
    was, Rails.logger = Rails.logger, ActiveSupport::Logger.new(logged)
    result = begin
      assemble(preset: preset, context: [
        { "name" => "door", "body" => "d" * 80 }, { "name" => "circle", "body" => "c" * 80 }, { "name" => "now", "body" => "n" * 40 }
      ])
    ensure
      Rails.logger = was
    end

    stage = result.snapshot.assembled["stages"].find { |s| s["name"] == "scenario" }
    assert_equal %w[door], stage["blocks"].map { |b| b["name"] }
    assert_equal %w[circle now], stage["left_out"].map { |b| b["name"] }
    assert stage["left_out"].all? { |b| b["tokens"].positive? }
    assert_match(/left out circle \(\d+\), now \(\d+\)/, logged.string)

    fits = assemble(context: [ { "name" => "door", "body" => "d" * 80 } ]).snapshot.assembled["stages"].find { |s| s["name"] == "scenario" }
    assert_not fits.key?("left_out")
  end

  test "the instruction stage is a trailing user message, from the request or the persona" do
    interviewer = persona("interviewer", instruction: "Ask the next question.")
    convo = conversation
    q = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "assistant", content: "Q1?")
    a = MessageNode.append!(conversation: convo, parent_hash: q.content_hash, role: "user", content: "A1.")

    result = assemble(conversation: convo, head: a, personas: [ interviewer ])
    assert_equal %w[assistant user user], result.messages.map { |m| m["role"] }
    assert_equal "Ask the next question.", result.messages.last["content"]

    result = assemble(conversation: convo, head: a, personas: [ interviewer ], instruction: "The writer is STUCK.")
    assert_equal "The writer is STUCK.", result.messages.last["content"]
    assert_equal "instruction", result.snapshot.assembled["stages"].last["name"]
  end

  test "an ensemble persona stage voices every speaker and tags history" do
    saffron = persona("saffron", system_core: "You are Saffron, precise.")
    maggie = persona("maggie", system_core: "You are Maggie, warm.")
    convo = conversation
    u = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "dinner?")
    s = MessageNode.append!(conversation: convo, parent_hash: u.content_hash, role: "assistant", speaker: "saffron", content: "Soup.")

    result = assemble(conversation: convo, head: s, personas: [ saffron, maggie ])
    assert_includes result.system, "ensemble of 2 speakers"
    assert_includes result.system, "## [saffron] Saffron\n\nYou are Saffron, precise."
    assert_includes result.system, "## [maggie] Maggie"
    assert_equal "[saffron]\nSoup.", result.messages.last["content"]
    assert_equal %w[saffron maggie], result.snapshot.assembled["stages"].first["persona"]

    single = assemble(conversation: convo, head: s, personas: [ saffron ])
    assert_equal "You are Saffron, precise.", single.system
    assert_equal "Soup.", single.messages.last["content"], "a single speaker is never tagged"
  end

  test "event nodes stay out of the prompt" do
    convo = conversation
    u = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "add soup")
    e = MessageNode.append!(conversation: convo, parent_hash: u.content_hash, role: "event", kind: "event", content: "Added Soup to the plan")
    result = assemble(conversation: convo, head: e)
    assert_equal [ "add soup" ], result.messages.map { |m| m["content"] }
  end

  test "situation is volatile trailing context, snapshotted after history and before instruction" do
    writer = Situation::Writer.new(principal: @principal, surface: "app:Test iPhone", clearance: "intimate")
    Situation.observe(person: @principal, observations: [
      { "kind" => "location", "value" => { "place" => "home" } },
      { "kind" => "company", "value" => { "with" => [ "kids" ] } },
      { "kind" => "topic", "slot" => "permit", "value" => { "text" => "the ADU permit" }, "realm" => "personal" }
    ], by: writer)
    convo = conversation(realm: "household")
    user = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "What now?")

    result = assemble(conversation: convo, head: user, instruction: "Keep it short.")
    assert_equal %w[user user user], result.messages.map { |message| message["role"] }
    assert_equal "What now?", result.messages.first["content"]
    assert_includes result.messages.second["content"], "[Situation: tester"
    assert_includes result.messages.second["content"], "company: with kids"
    assert_includes result.messages.second["content"], "topic (tester"
    assert_equal "Keep it short.", result.messages.last["content"]
    assert_equal %w[history situation instruction], result.snapshot.assembled["stages"].last(3).map { |stage| stage["name"] }
    assert_equal %w[household personal], result.snapshot.assembled["stages"].find { |stage| stage["name"] == "situation" }["realms"].sort
    assert_equal "personal", convo.reload.taint_realm
  end

  test "a turn can opt out of situation or select another household person" do
    tessa = Principal.create!(name: "tessa", kind: "human", max_clearance: "household")
    writer = Situation::Writer.new(principal: tessa, surface: "shortcuts", clearance: "household")
    Situation.observe(person: tessa, observations: [ { "kind" => "location", "value" => { "place" => "home" } } ], by: writer)
    convo = conversation
    user = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "Dinner?")

    selected = assemble(conversation: convo, head: user, situation: { person: "tessa" })
    assert_includes selected.messages.last["content"], "Situation: tessa"
    assert_includes selected.messages.last["content"], "location: home"

    opted_out = assemble(conversation: convo, head: user, situation: false)
    assert_equal [ "Dinner?" ], opted_out.messages.map { |message| message["content"] }
    assert_nil opted_out.snapshot.assembled["stages"].find { |stage| stage["name"] == "situation" }
  end

  test "only a person's key may name whose situation a turn renders" do
    writer = Situation::Writer.new(principal: @principal, surface: "test", clearance: "intimate")
    Situation.observe(person: @principal, observations: [
      { "kind" => "topic", "slot" => "permit", "value" => { "text" => "the ADU permit" } }
    ], by: writer)
    convo = conversation
    user = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "Hi")
    Current.principal = Principal.create!(name: "helper", kind: "agent", max_clearance: "intimate")

    error = assert_raises(Situation::Invalid) { assemble(conversation: convo, head: user, situation: { person: "tester" }) }
    assert_match "person's key", error.message
    assert_equal [ "Hi" ], assemble(conversation: convo, head: user).messages.map { |message| message["content"] }
  end

  test "a recall budget the persona chose is hers; the stage's own only caps the default" do
    robyn = persona("robyn")
    convo = conversation
    6.times { |i| Memory.remember!(about: "persona:robyn", author: robyn.memory_entity, realm: "personal", body: "soup night #{i}: " + ("garlic " * 110)) }
    head = MessageNode.append!(conversation: convo, parent_hash: MessageNode::ROOT, role: "user", content: "soup and garlic?")
    recalled = lambda do |options|
      robyn.update!(memory: options)
      scope = Memory::Scope.build(personas: [ robyn ], conversation: convo)
      assemble(conversation: convo, head: head, personas: [ robyn ], memory: scope)
        .snapshot.assembled["stages"].find { |s| s["name"] == "memory" }["observations"].size
    end

    assert_equal 2, recalled.({ "recall" => true, "own" => true }), "the default: 600 tokens"
    assert_equal 4, recalled.({ "recall" => true, "own" => true, "budget" => 900 }), "room for more"
    assert_equal 1, recalled.({ "recall" => true, "own" => true, "budget" => 200 }), "and a smaller one still narrows"
  end
end
