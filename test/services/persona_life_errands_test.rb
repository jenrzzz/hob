require "test_helper"

# What she said she'd go and do (MELUZINA.md, "Errands"): kept with `later`
# in a conversation, brought to her by her next beat of her own, closed
# there, and shown back to her in conversation once it's done.
class PersonaLifeErrandsTest < ActiveSupport::TestCase
  LIFE = {
    "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
    "odds" => { "0-5" => 0.2, "6-23" => 0.05 }, "min_gap_minutes" => 180, "dial" => "rare",
    "beats" => { "kitchen" => [ "She is cooking something." ], "cats" => [ "One cat crime." ] }
  }.freeze
  NOW = Time.utc(2026, 12, 16, 8) # 2am in Chicago

  Roll = Struct.new(:value) do
    def rand(max = nil)
      max ? 0 : value
    end
  end

  setup do
    @home = conversation(realm: "intimate")
    @mel = persona("mel")
    @mel.update!(life: LIFE.merge("home" => @home.id))
    @life = PersonaLife.new(@mel)
  end

  def personal(&) = Clearance.with("personal", &)

  def promise(what, at: NOW - 3.hours)
    personal { Current.set(surface: "test") { @life.errands.promise!(what, at: at) } }
  end

  def beat(*calls)
    @fake.call_tools([ *calls, { id: "d1", name: "diary", arguments: { entry: "did a thing #{SecureRandom.hex(3)}" } } ])
    @fake.reply("")
    before = @fake.calls.size
    @life.beat!(now: NOW, rng: Random.new(1))
    @fake.calls[before]
  end

  test "she keeps what she says she'll go and do with later, in a conversation" do
    @fake.call_tools([ { id: "l1", name: "later", arguments: { what: "write the starlite note" } } ])
    @fake.reply("ok. going to go write it")
    ChatTurn.new(conversation: @home, branch: @home.branch, persona: @mel, content: "write it up?").call

    assert_includes @fake.calls.first.tools.map { |t| t["name"] }, "later"
    errand = personal { @life.errands.open.sole }
    assert_equal "write the starlite note", errand.body
    assert_equal "personal", errand.realm, "kept at her life's realm, where her beats read it"
    assert_equal @mel.memory_entity.id, errand.author_entity_id

    @fake.reply("hi")
    ChatTurn.new(conversation: @home, branch: @home.branch, persona: @mel, content: "hey").call
    assert_match(/Things you said you'd go and do.*\n  - write the starlite note/, @fake.calls.last.system)
  end

  test "the same thing said twice is one errand, and only a few wait at once" do
    first = promise("write the starlite note")
    assert_equal first, promise("Write the  starlite note")
    promise("finish the shed's back wall")
    promise("look up the hyoid")
    assert_raises(PersonaLife::Invalid) { promise("one more") }
    assert_raises(PersonaLife::Invalid) { promise("  ") }
  end

  test "her next beat goes to it ahead of a lane, and she closes it with where it went" do
    promise("write the starlite note")
    call = beat({ id: "e1", name: "errand", arguments: { outcome: "done", where: "~/workshop/notes/starlite.md" } })

    page = call.messages.last["content"].to_s
    assert_match(/THIS BEAT - something you said you'd go and do, about 3 hours ago: "write the starlite note"/, page)
    refute_match(/drawn at random/, page)
    assert_includes call.tools.map { |t| t["name"] }, "errand"
    personal do
      assert_equal "errand", @life.diary.first.source["lane"]
      assert_empty @life.errands.open
      done = @life.errands.done(NOW).sole
      assert_equal "~/workshop/notes/starlite.md", done.source["where"]
    end

    @fake.reply("hi")
    travel_to(NOW) { ChatTurn.new(conversation: @home, branch: @home.branch, persona: @mel, content: "hey").call }
    assert_match(/Done, since you said you would:\n  - write the starlite note \(~\/workshop\/notes\/starlite\.md\)/,
                 @fake.calls.last.system)

    refute_includes beat.tools.map { |t| t["name"] }, "errand", "a closed errand brings no beat"
  end

  test "one left open comes back once more, then lapses without a word" do
    promise("write the starlite note")
    beat
    second = beat.messages.last["content"].to_s
    assert_match(/starlite note/, second)
    assert_match(/this is its last/, second)
    third = beat
    refute_match(/starlite note/, third.messages.last["content"].to_s)
    personal do
      assert_empty @life.errands.open
      assert_empty @life.errands.done(NOW)
      assert_not_includes @life.render.to_s, "starlite", "a lapsed errand isn't held over her"
    end
  end

  test "she can let one go" do
    promise("write the starlite note")
    beat({ id: "e1", name: "errand", arguments: { outcome: "let_go" } })
    personal do
      assert_empty @life.errands.open
      assert_empty @life.errands.done(NOW)
    end
  end

  test "one waiting lifts a quiet hour's odds" do
    afternoon = Time.utc(2026, 12, 16, 20) # 2pm in Chicago, odds 0.05
    refute @life.due?(now: afternoon, rng: Roll.new(0.1))
    promise("write the starlite note", at: afternoon - 10.minutes)
    refute personal { @life.due?(now: afternoon, rng: Roll.new(0.1)) }, "not the moment it's said"
    assert personal { @life.due?(now: afternoon + 1.hour, rng: Roll.new(0.1)) }
  end

  test "remember can't write one: errands are her life's to keep" do
    assert_includes Memory::Tools::LIFE_KINDS, "errand"
  end
end
