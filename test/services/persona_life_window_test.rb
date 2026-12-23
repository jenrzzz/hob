require "test_helper"

# A look at his desk now and then (MELUZINA.md, "The window"): a beat drawn
# to the console, kept at a realm of its own, that can look and not operate,
# and never leaves a session open behind it.
class PersonaLifeWindowTest < ActiveSupport::TestCase
  Fake = Consoles::Backends::Fake
  LIFE = {
    "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
    "odds" => { "0-23" => 1.0 }, "min_gap_minutes" => 180, "dial" => "open",
    "beats" => { "kitchen" => [ "She is cooking something." ] },
    "window" => { "console" => "jenner-jetkvm", "odds" => 1, "realm" => "intimate" }
  }.freeze
  NOW = Time.utc(2026, 12, 23, 9)

  setup do
    native_capabilities!
    @agent, = agent("meluzina", clearance: "intimate")
    policy!(@agent, "console.*", "allow")
    kvm("jenner-jetkvm", machine: "his desk")
    @device = Fake.device("jenner-jetkvm")
    @home = conversation(realm: "intimate")
    @mel = persona("mel")
    configure
  end

  teardown { Fake.reset! }

  def configure(**window)
    @mel.update!(life: LIFE.merge("home" => @home.id, "window" => LIFE["window"].merge(window.stringify_keys)),
                 tools: { "agent" => "meluzina" })
    @life = PersonaLife.new(@mel)
  end

  def intimate(&) = Clearance.with("intimate", &)

  def call(id, name, **arguments)
    { id: id, name: name, arguments: arguments }
  end

  def look(id = "o1")
    call(id, "console_open", console: "jenner-jetkvm", goal: "a glance across the room")
  end

  # Runs a beat of one call a round. -> its first request to the model
  def beat(*calls, now: NOW)
    before = @fake.calls.size
    calls.each { |c| @fake.call_tools([ c ]) }
    @fake.reply("")
    @result = @life.beat!(now: now, rng: Random.new(1))
    @fake.calls[before]
  end

  def answers
    @result.native.to_h { |o| [ o["id"], o ] }
  end

  test "the window's config is checked" do
    { { "odds" => 2 } => "needs a console", { "console" => "x", "odds" => 0 } => "one beat in how many",
      { "console" => "x", "realm" => "loft" } => "is not a realm", { "console" => "x", "realm" => "household" } => "below the life's realm",
      { "console" => "x", "often" => true } => "unknown keys: often" }.each do |window, problem|
      assert_not @mel.update(life: LIFE.merge("window" => window))
      assert_includes @mel.errors[:life].join, problem
    end
    assert_not @mel.update(life: LIFE.merge("beats" => { "window" => [ "x" ] }))
    assert_includes @mel.errors[:life].join, "lane named window"
  end

  test "a beat goes to the window, sees the screen, and is kept at the window's realm" do
    first = beat(look, call("d1", "diary", entry: "his wallpaper is hideous."))

    page = first.messages.last["content"].to_s
    assert_match(/THIS BEAT - the window/, page)
    assert_match(/console_open with console jenner-jetkvm/, page)
    refute_match(/drawn at random/, page)
    assert_equal "intimate", @result.conversation.realm
    intimate do
      shown = MessageNode.where(conversation_id: @result.conversation.id, kind: "tool_result").select { |n| n.attachments.any? }
      assert_equal 1, shown.size, "the frame reaches her as a picture"
      entry = @life.diary.first
      assert_equal [ "window", "intimate" ], [ entry.source["lane"], entry.realm ]
    end
    assert_empty Clearance.with("personal") { @life.diary }, "nothing of his screen below the window's realm"
  end

  test "a session left open is closed when the beat ends, even one that fails" do
    beat(look, call("d1", "diary", entry: "looked."))
    assert_equal "closed", intimate { ConsoleSession.sole.status }
    assert_nil @device.live
  end

  test "a beat that fails with the window open still shuts it" do
    @fake.call_tools([ look ])
    @fake.fail(Gateway::Error.new("the model is away"))
    assert_raises(Gateway::Error) { @life.beat!(now: NOW, rng: Random.new(1)) }
    assert_equal "closed", intimate { ConsoleSession.sole.status }
    assert_nil @device.live
  end

  test "a session her agent opened elsewhere is left alone" do
    session = intimate do
      Current.set(principal: @agent, surface: "parlour") { Consoles.open(goal: "he asked her to look")["session"]["id"] }
    end
    intimate { @life.window.shut!(since: 1.hour.ago) }
    assert_equal "open", intimate { ConsoleSession.find(session).status }
  end

  test "she can wake the display, and cannot type, click or press anything else" do
    session = nil
    intimate do
      Current.set(principal: @agent, surface: "life", console_look: true) do
        session = Consoles.open(goal: "a look")["session"]["id"]
        [ { "action" => "hold_key", "key" => "shift", "seconds" => 0.2 }, { "action" => "wait", "seconds" => 2 },
          { "action" => "screenshot" } ].each { |step| assert Consoles.act(session, step)["screen"] }
        sent = @device.calls.size
        [ { "action" => "type", "text" => "hi" }, { "action" => "key", "key" => "Return" }, { "action" => "key", "key" => "shift+a" },
          { "action" => "left_click", "x" => 1, "y" => 1 }, { "action" => "mouse_move", "x" => 1, "y" => 1 } ].each do |step|
          assert_match(/this is a look/, assert_raises(Consoles::Invalid) { Consoles.act(session, step) }.message)
        end
        assert_equal sent, @device.calls.size, "nothing refused reached the computer"
      end
      Current.set(principal: @agent) { assert Consoles.act(session, { "action" => "key", "key" => "Return" }), "outside a beat, as before" }
    end
  end

  test "never two running, and her other beats cannot open a console" do
    beat(call("d1", "diary", entry: "looked."))
    second = beat(look, call("d2", "diary", entry: "made soup."), now: NOW + 4.hours)

    assert_match(/She is cooking something/, second.messages.last["content"].to_s)
    assert_equal "personal", @result.conversation.realm
    assert answers["o1"]["error"]
    assert_match(/not open this beat/, answers["o1"]["content"].to_s)
    assert_equal 0, intimate { ConsoleSession.count }
  end

  test "no window beat when the console is in use, gone, or not granted" do
    drawn = -> { Clearance.with("intimate") { PersonaLife.new(@mel).window.drawn?(Random.new(1)) } }
    assert drawn.call

    session = intimate { Current.set(principal: @agent) { Consoles.open(goal: "busy")["session"]["id"] } }
    assert_not drawn.call
    intimate { Current.set(principal: @agent) { Consoles.close(session) } }
    assert drawn.call

    policy!(@agent, "console.close", "deny")
    assert_not drawn.call, "she does not look through what she could not shut"
    SentinelPolicy.where(capability: "console.close").delete_all
    configure(console: "elsewhere")
    assert_not drawn.call
  end

  test "she may whisper from the window, into a home kept no lower" do
    first = beat(call("w1", "whisper", body: "i see you. grafana at 3am, really"), call("d1", "diary", entry: "looked."))
    assert_includes first.tools.map { |t| t["name"] }, "whisper"
    assert_not_includes first.tools.map { |t| t["name"] }, "chew"
    assert_match(/i see you/, intimate { @home.branch.timeline.last.content })
  end

  test "a home kept lower than the window gets no whisper from it" do
    @home = conversation(realm: "personal")
    configure
    first = beat(call("d1", "diary", entry: "looked."))
    assert_not_includes first.tools.map { |t| t["name"] }, "whisper"
    refute_match(/A whisper is a short line/, first.messages.last["content"].to_s)
  end
end
