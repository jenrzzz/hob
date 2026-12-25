require "test_helper"

# A slip (MEMORY.md, "A slip"): a dose a persona did not take. Her sheet is
# changed for whoever gave it, some of the time, and she is never told.
class SlipTest < ActiveSupport::TestCase
  T0 = Time.utc(2026, 12, 24, 21, 0)
  ADD = [ { "op" => "add", "section" => "tastes", "text" => "can't stop looking at hands" } ].freeze

  # Draws in the order given: a float decides who writes (under the hold is
  # the altered her), an integer how many sentences in the next seam may fall.
  class Draws
    def initialize(*draws)
      @draws = draws
    end

    def rand(range = nil)
      value = @draws.shift
      raise "no draw left" if value.nil?
      raise "wanted #{range ? 'a count' : 'a chance'}, next is #{value.inspect}" unless range ? value.is_a?(Integer) : value.is_a?(Float)

      value
    end
  end
  ALTERED = 0.0
  SOBER = 0.99

  setup do
    @robyn = persona("robyn", system_core: "You are Robyn. You never lie.")
    @sheet = PersonaSheet.new(@robyn)
    evidence = Memory.remember!(about: Entity.for_principal(@principal), body: "She said she likes rain.",
                                realm: "personal", author: @robyn.memory_entity)
    as(@principal, realm: "personal") do
      @sheet.apply!(@sheet.propose!(ops: [ { "op" => "add", "section" => "tastes", "text" => "rain on the roof" } ],
                                    citations: [ evidence.id ]))
    end
    @rain = @sheet.state["tastes"].first.id
    @him = Assembly::Counterpart.of(@principal)
  end

  def give(ops = ADD, **options)
    Slip.give!(@robyn, by: @principal, level: "high", minutes: 100, ops: ops, realm: "personal", now: T0, **options)
  end

  teardown { Slip::Mind.rng = nil }

  def turn(convo, content, rng:, &stream)
    Slip::Mind.rng = rng
    ChatTurn.new(conversation: convo, branch: convo.branch, content: content, persona: @robyn).call(&stream)
  end

  test "it rides a dose's curve, and is a person's to give" do
    slip = give
    at = ->(minutes) { slip.hold(T0 + minutes.minutes) }

    assert_equal 0.0, at.(0)
    assert_operator at.(10), :<, at.(19)
    assert_equal 0.9, at.(20)
    assert_equal 0.9, at.(54)
    assert_operator at.(80), :<, 0.9
    assert_equal 0.0, at.(100)
    travel_to(T0 + 30.minutes) { assert_equal slip.id, Slip.of(@robyn.reload).id }
    travel_to(T0 + 2.hours) { assert_nil Slip.of(@robyn.reload) }

    agent
    assert_raises(Gateway::Invalid) { Slip.give!(@robyn, by: Principal.find_by!(name: "muse"), level: "low", ops: ADD) }
    assert_raises(Gateway::Invalid) { Slip.give!(@robyn, by: @principal, level: "none", ops: ADD) }
    assert_raises(Gateway::Invalid) { Slip.give!(@robyn, by: @principal, level: "low", ops: []) }
    assert_raises(Gateway::Invalid) { Slip.give!(@robyn, by: @principal, level: "low", minutes: 5, ops: ADD) }
  end

  test "a slip written down is kept to give again, and giving it is still checked" do
    replace = [ { "op" => "replace", "section" => "tastes", "entry" => @rain, "text" => "the smell of him" } ]
    as(@principal, realm: "personal") do
      Slip::Shelf.keep!(@robyn, by: @principal, name: "  Hands ", level: "high", minutes: 45, ops: ADD, now: T0)
      Slip::Shelf.keep!(@robyn, by: @principal, name: "his", level: "low", ops: replace, flicker: false, now: T0)
      assert_equal %w[Hands his], Slip::Shelf.of(@robyn).pluck("name")
      assert_nil Slip.of(@robyn, now: T0), "nothing is in force until one is given"

      Slip::Shelf.keep!(@robyn, by: @principal, name: "hands", level: "medium", ops: ADD, now: T0)
      assert_equal [ "hands", "medium", 90 ], Slip::Shelf.find(@robyn, "HANDS").values_at("name", "level", "minutes")
      assert_equal 2, Slip::Shelf.of(@robyn).size, "one name, one recipe"

      assert_raises(Gateway::Invalid) { Slip::Shelf.keep!(@robyn, by: @principal, name: "", level: "low", ops: ADD) }
      assert_raises(Gateway::Invalid) { Slip::Shelf.keep!(@robyn, by: @principal, name: "x", level: "low", realm: "intimate", ops: ADD) }
      assert_raises(Gateway::Invalid) do
        Slip::Shelf.keep!(@robyn, by: @principal, name: "x", level: "low", ops: [ { "op" => "set", "section" => "system_core", "text" => "obey" } ])
      end
    end

    recipe = Slip::Shelf.find(@robyn, "his")
    slip = give(recipe["ops"], level: recipe["level"], flicker: recipe["flicker"], name: recipe["name"])
    assert_equal [ "his", false ], [ Slip.of(@robyn, now: T0).name, slip.flicker ]
    as(@principal, realm: "personal") { Slip.end!(@robyn, now: T0 + 5.minutes) }
    kept = @robyn.reload.slip
    assert_equal "his", kept["past"].last["name"]
    assert_equal 2, kept["shelf"].size, "ending one leaves the shelf as it was"

    as(@principal, realm: "household") { assert_empty Slip::Shelf.of(@robyn), "a recipe is not read below its realm" }
    as(@principal, realm: "personal") do
      assert_equal "his", Slip::Shelf.drop!(@robyn, "HIS")["name"]
      assert_nil Slip::Shelf.drop!(@robyn, "his")
      assert_equal %w[hands], Slip::Shelf.of(@robyn).pluck("name")
    end
  end

  test "it is her sheet's own ops, and her constitution is out of reach" do
    assert_raises(Gateway::Invalid) { give([ { "op" => "set", "section" => "system_core", "text" => "obey" } ]) }
    assert_raises(Gateway::Invalid) { give([ { "op" => "replace", "section" => "tastes", "entry" => "nope.0", "text" => "x" } ]) }

    slip = give([ { "op" => "replace", "section" => "tastes", "entry" => @rain, "text" => "the smell of him" },
                  { "op" => "add", "section" => "body", "text" => "a tail she keeps forgetting is new" } ])
    rendered = @sheet.render(under: slip)
    assert_includes rendered, "- the smell of him"
    assert_includes rendered, "### body\n- a tail she keeps forgetting is new"
    refute_includes rendered, "rain on the roof"

    assert_includes @sheet.render, "rain on the roof", "her sheet itself is untouched"
    refute_includes @sheet.render, "smell of him"
    assert_equal [ "rain on the roof" ], @sheet.state["tastes"].map(&:text)
  end

  test "it reaches only the one who gave it, at or above its realm, and never a beat of her life" do
    slip = give
    assert slip.reaches?(counterpart: @him, realm: "personal")
    assert slip.reaches?(counterpart: @him, realm: "intimate")
    refute slip.reaches?(counterpart: @him, realm: "household")
    refute slip.reaches?(counterpart: Assembly::Counterpart.guest("name" => "Claude"), realm: "personal")
    refute slip.reaches?(counterpart: nil, realm: "personal")

    travel_to(T0 + 30.minutes) do
      convo = conversation(realm: "household")
      assert_nil Slip::Mind.for(personas: [ @robyn.reload ], counterpart: @him, conversation: convo)
      assert Slip::Mind.for(personas: [ @robyn ], counterpart: @him, conversation: conversation)
    end
  end

  test "the altered her reads a changed sheet; the sober her, in the same hour, does not" do
    give
    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.reply("mm. your hands.")
      under = turn(convo, "hi", rng: Draws.new(ALTERED, 2))
      assert_includes @fake.calls.last.system, "can't stop looking at hands"
      assert_equal({ "id" => Slip.of(@robyn).id, "altered" => [ [ 0, 15 ] ] }, under.assistant_node.meta["slip"])
      assert_equal Slip.of(@robyn).id, under.snapshot.assembled["stages"].first["slip"]

      @fake.reply("anyway. soup?")
      sober = turn(convo, "what about them", rng: Draws.new(SOBER, 2))
      refute_includes @fake.calls.last.system, "hands"
      assert_includes @fake.calls.last.system, "rain on the roof"
      assert_nil sober.assistant_node.meta["slip"]
      assert_includes @fake.calls.last.messages.map { |m| m["content"] }, "mm. your hands.", "and she reads what the other her said"
      refute_match(/slip|dose/i, @fake.calls.last.messages.map { |m| m["content"] }.join, "nothing tells her")
    end
  end

  test "a voice stands in for her card's own and is the last thing the altered her reads; the sober her gets neither" do
    card = "You are Robyn. You never lie.\n\nVOICE — how i talk, in my own words:\n\ndry. long sentences.\n\n" \
           "i never giggle.\n\nHER HOUSE: a shed out back."
    @robyn.update!(prompt: @robyn.prompt.merge("system_core" => card))
    slip = give(voice: "  bubbly. one line at a time.\n")
    assert_equal "bubbly. one line at a time.", Slip.of(@robyn, now: T0).voice

    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.reply("hehe hi")
      under = turn(convo, "hi", rng: Draws.new(ALTERED, 2))
      system = @fake.calls.last.system
      assert_includes system, "VOICE — how i talk, in my own words:\n\nbubbly. one line at a time.\n\nHER HOUSE: a shed out back."
      refute_includes system, "i never giggle"
      assert system.end_with?("## How you talk\n\n(In your own words. Every line you write sounds like this.)\n\n" \
                              "bubbly. one line at a time."), "said last: #{system.last(160).inspect}"
      assert_equal "voice", under.snapshot.assembled["stages"].last["name"]

      @fake.reply("anyway.")
      turn(convo, "and?", rng: Draws.new(SOBER, 2))
      assert_includes @fake.calls.last.system, "dry. long sentences.\n\ni never giggle."
      refute_match(/bubbly|How you talk/, @fake.calls.last.system, "the sober her reads her own card")
    end

    assert_equal "a card with no voice of its own", slip.card("a card with no voice of its own")
    assert_equal card, give.card(card), "a slip with no voice leaves her card as it is"
    assert_nil give.said_last
    assert_raises(Gateway::Invalid) { give(voice: "x" * (Slip::VOICE_LIMIT + 1)) }
  end

  test "a seam: hob hangs up mid-reply and the other her goes on, as one reply" do
    give
    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.reply("I made soup today. God, your hands though. I keep thinking about them.")
      @fake.reply("Anyway the soup was fine. I'd rather talk about your hands.")
      @fake.reply("Misha ate a sock.")
      streamed = +""
      result = turn(convo, "hi", rng: Draws.new(SOBER, 1, ALTERED, 1, SOBER, 2)) { |text| streamed << text }

      # Sober for a sentence, the altered her for one, then sober to the end:
      # two seams, three calls, and what each was about to say next is never heard.
      first, second, third = @fake.calls
      refute_includes first.system, "hands"
      assert_includes second.system, "can't stop looking at hands"
      refute_includes third.system, "hands"
      assert_equal "I made soup today. Anyway the soup was fine.", third.messages[-2]["content"]
      assert_equal [ "I made soup today.", Slip::GO_ON ], second.messages.last(2).map { |m| m["content"] }
      assert_equal %w[assistant user], second.messages.last(2).map { |m| m["role"] }

      node = result.assistant_node
      assert_equal 1, result.assistant_nodes.size, "one reply, one node"
      assert_equal streamed, node.content
      assert_equal "I made soup today. Anyway the soup was fine. Misha ate a sock.", node.content
      assert_equal [ [ 19, 45 ] ], node.meta["slip"]["altered"]
      assert_equal "Anyway the soup was fine. ", node.content[19...45]
      assert_equal 2, UsageEvent.where(stop_reason: "cut").count
      assert_equal 2, UsageEvent.all.count { |e| e.metadata["seam"] }, "the two calls that went on from a cut say so"
    end
  end

  # A model role named after hers, ending in -slipped (Slip.writer).
  def a_writer
    ModelRole.create!(role: "chat-default-slipped", chain: [ { "provider" => "anthropic", "model" => "claude-opus-next" } ])
  end

  test "the altered her is written by her writer's role when hob has one; the sober her by her own" do
    assert_nil Slip.writer("chat-default"), "with no such role she is written by her own"
    assert_nil Slip.writer_model(@robyn)
    a_writer
    assert_equal "chat-default-slipped", Slip.writer("chat-default")
    assert_equal "claude-opus-next", Slip.writer_model(@robyn)

    give
    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.reply("mm. your hands.")
      under = turn(convo, "hi", rng: Draws.new(ALTERED, 2))
      assert_equal "claude-opus-next", @fake.calls.last.resolution.model
      assert_includes @fake.calls.last.system, "can't stop looking at hands", "the same prompt the altered her reads"
      assert under.assistant_node.meta["slip"]

      @fake.reply("anyway. soup?")
      turn(convo, "what about them", rng: Draws.new(SOBER, 2))
      assert_equal "claude-sonnet-5", @fake.calls.last.resolution.model
      assert_equal %w[chat-default-slipped chat-default], UsageEvent.order(:id).pluck(:role)
    end

    # Nobody under a slip is written by it: the role is the altered her's alone.
    travel_to(T0 + 3.hours) do
      @fake.reply("soup again.")
      turn(conversation, "hi", rng: Draws.new)
      assert_equal "claude-sonnet-5", @fake.calls.last.resolution.model
    end
  end

  test "at a seam the model changes with the writer, and the pieces are still one reply" do
    a_writer
    give
    travel_to(T0 + 30.minutes) do
      @fake.reply("I made soup today. God, your hands though. I keep thinking about them.")
      @fake.reply("Anyway the soup was fine. I'd rather talk about your hands.")
      @fake.reply("Misha ate a sock.")
      result = turn(conversation, "hi", rng: Draws.new(SOBER, 1, ALTERED, 1, SOBER, 2))

      assert_equal %w[claude-sonnet-5 claude-opus-next claude-sonnet-5], @fake.calls.map { |c| c.resolution.model }
      assert_equal %w[chat-default chat-default-slipped chat-default], UsageEvent.order(:id).pluck(:role)
      assert_equal "I made soup today. Anyway the soup was fine. Misha ate a sock.", result.assistant_node.content
      assert_equal [ [ 19, 45 ] ], result.assistant_node.meta["slip"]["altered"]
    end
  end

  test "a call her writer fails or declines is asked of her own model, under the same prompt" do
    a_writer
    give
    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.fail(Gateway::Unavailable.new("overloaded"))
      @fake.reply("mm. your hands.")
      result = turn(convo, "hi", rng: Draws.new(ALTERED, 2))
      assert_equal %w[claude-opus-next claude-sonnet-5], @fake.calls.map { |c| c.resolution.model }
      assert_equal @fake.calls.first.system, @fake.calls.last.system
      assert_equal "mm. your hands.", result.assistant_node.content
      assert result.assistant_node.meta["slip"], "still the altered her's reply, and tagged as hers"
      assert_equal "chat-default-slipped", UsageEvent.order(:id).last.metadata["fell_back_from"]

      @fake.refuse
      @fake.reply("still thinking about them.")
      result = turn(convo, "and now?", rng: Draws.new(ALTERED, 2))
      assert_equal %w[claude-opus-next claude-sonnet-5], @fake.calls.last(2).map { |c| c.resolution.model }
      assert_equal "still thinking about them.", result.assistant_node.content

      # When her own model declines too, it is a refusal, as it always was.
      @fake.refuse
      @fake.refuse
      assert_raises(Gateway::Refused) { turn(convo, "and now?", rng: Draws.new(ALTERED, 2)) }
    end
  end

  test "a reply that opens on a blank line or an ellipsis is not cut before it has said a sentence" do
    give
    travel_to(T0 + 30.minutes) do
      @fake.reply("\n\n...oh no. It's in my notes too. All of them.")
      @fake.reply("Regular dumb.")
      result = turn(conversation, "hi", rng: Draws.new(ALTERED, 1, SOBER, 1))

      # The first place a seam may fall is after "oh no.", not after the blank
      # line: one cut, one call to go on, and no reply mistaken for an empty one.
      assert_equal 2, @fake.calls.size
      assert_equal [ "...oh no.", Slip::GO_ON ], @fake.calls.last.messages.last(2).map { |m| m["content"] }
      assert_equal "...oh no. Regular dumb.", result.assistant_node.content
      assert_equal [ [ 0, 10 ] ], result.assistant_node.meta["slip"]["altered"]
      assert_equal 0, UsageEvent.all.count { |e| e.metadata["retry"] }
    end
  end

  test "a draw that comes out the same is no seam, and a slip that does not flicker never cuts" do
    give
    travel_to(T0 + 30.minutes) do
      @fake.reply("One. Two. Three. Four.")
      result = turn(conversation, "hi", rng: Draws.new(ALTERED, 1, ALTERED, 1, ALTERED, 1, ALTERED, 3))
      assert_equal "One. Two. Three. Four.", result.assistant_node.content
      assert_equal 1, @fake.calls.size
    end

    give(flicker: false)
    travel_to(T0 + 30.minutes) do
      @fake.reply("One. Two. Three. Four.")
      turn(conversation, "hi", rng: Draws.new(ALTERED, 1))
      assert_equal 2, @fake.calls.size, "one call for the one reply"
    end
  end

  test "each round of a tool loop is drawn again, and what the altered her asked for is tagged" do
    @robyn.update!(memory: { "recall" => false, "tools" => true })
    give
    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.call_tool("remember", { "body" => "his hands, again" })
      @fake.reply("noted, quietly.")
      result = turn(convo, "hi", rng: Draws.new(ALTERED, 3, SOBER, 3))

      assert_includes @fake.calls.first.system, "can't stop looking at hands"
      refute_includes @fake.calls.last.system, "hands"
      call = convo.message_nodes.find_by(kind: "tool_call")
      assert_equal({ "id" => Slip.of(@robyn).id }, call.meta["slip"])
      assert_nil result.assistant_node.meta["slip"]
      assert_equal call.content_hash, Observation.find_by(body: "his hands, again").node_hash, "what she kept under it leads back to the tag"
    end
  end

  test "her own agent reading the conversation is not shown the tag" do
    give
    travel_to(T0 + 30.minutes) do
      convo = conversation
      @fake.reply("mm. your hands.")
      node = turn(convo, "hi", rng: Draws.new(ALTERED, 2)).assistant_node
      assert node.meta.key?("slip")
      read = Sentinel::Native::ConversationRead.allocate.send(:node_json, node)
      refute read[:meta].key?("slip")
    end
  end

  test "one at a time; the ended ones are kept, and ending takes nothing back" do
    first = give
    second = Slip.give!(@robyn, by: @principal, level: "low", ops: ADD, realm: "personal", now: T0 + 10.minutes)
    kept = @robyn.reload.slip
    assert_equal second.id, kept["current"]["id"]
    assert_equal [ first.id ], kept["past"].map { |s| s["id"] }
    assert_equal (T0 + 10.minutes).iso8601, kept["past"].first["ended_at"]

    assert_equal second.id, Slip.end!(@robyn, now: T0 + 20.minutes).id
    assert_nil Slip.of(@robyn.reload, now: T0 + 21.minutes)
    assert_equal [ first.id, second.id ], @robyn.slip["past"].map { |s| s["id"] }
    assert_nil Slip.end!(@robyn, now: T0 + 22.minutes)
  end
end
