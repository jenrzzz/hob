require "test_helper"

# A persona's sleep (MELUZINA.md, "The night"): she goes under, the night's
# dreams run on the life's clock, she is not disturbed, and a night cut
# short says so.
class PersonaLifeSleepTest < ActiveSupport::TestCase
  LIFE = { "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
           "odds" => { "0-23" => 1.0 }, "min_gap_minutes" => 1, "beats" => { "kitchen" => [ "She is cooking." ] },
           "sleep" => { "bedtime" => 6, "pass_out_after" => 3 } }.freeze
  T0 = Time.utc(2026, 12, 13, 12) # 6am in Chicago

  setup do
    @mel = persona("mel")
    @mel.update!(life: LIFE, memory: { "recall" => true, "tools" => true }, tools: { "dose" => true })
    @life = PersonaLife.new(@mel)
    @sleep = @life.sleep
  end

  def hers(kind)
    Clearance.with("personal") { @life.mine(kind).order(:created_at).to_a }
  end

  test "a sleep config is checked" do
    assert_not @mel.update(life: LIFE.merge("sleep" => { "bedtime" => 30 }))
    assert_not @mel.update(life: LIFE.merge("sleep" => { "bedtime" => 6, "loud" => true }))
    assert_not @mel.update(life: LIFE.merge("sleep" => true))
    assert @mel.update(life: LIFE.merge("sleep" => { "bedtime" => 6 }))
  end

  test "a night is planned when she goes under: uneven, shallow first, deepest last, clear before morning" do
    20.times do |seed|
      @mel.update_columns(sleep: {})
      @sleep.fall_asleep!(hint: "long", now: T0, rng: Random.new(seed))
      cycles = @sleep.cycles
      assert_includes 5..6, cycles.size
      times = cycles.map { |c| Time.iso8601(c["at"]) }
      assert_equal times.sort, times
      assert_operator times.first, :>, T0
      assert_operator times.last, :<=, @sleep.until_at - PersonaLife::Sleep::CLEAR_BEFORE_WAKING
      assert_equal %w[early early], cycles.first(2).map { |c| c["style"] }
      assert_equal [ "late", "none", "high" ], cycles.last.values_at("style", "seed", "level")
      assert_equal "medium", cycles[-2]["level"]
      assert(cycles[2..-3].all? { |c| c["style"] == "middle" && c["level"] == "low" })
      assert_includes (510 * 60)..(750 * 60), @sleep.until_at - T0
    end

    @mel.update_columns(sleep: {})
    @sleep.fall_asleep!(hint: "nap", now: T0, rng: Random.new(1))
    assert_includes 1..2, @sleep.cycles.size
    assert_raises(PersonaLife::Invalid) { @sleep.fall_asleep!(now: T0) }
  end

  test "she goes under with the sleep tool, and her own dose ends" do
    Dose.take!(@mel, level: "high", minutes: 200)
    tools = PersonaLife::Sleep::Tools.build(personas: [ @mel ])
    outcome = tools.execute({ "name" => "sleep", "arguments" => { "hint" => "nap", "intention" => "the shed's back wall" } })

    refute outcome.error
    assert @sleep.asleep?
    assert_equal "the shed's back wall", @sleep.state["intention"]
    assert_nil Dose.of(@mel.reload)
    assert_nil PersonaLife::Sleep::Tools.build(personas: [ @mel ]), "asleep, there is no going to sleep"
  end

  test "the clock runs the night's dreams as they come due, then the morning; no beat meanwhile" do
    @sleep.fall_asleep!(hint: "nap", now: T0, rng: Random.new(3))
    first = Time.iso8601(@sleep.cycles.first["at"])
    Clearance.with("personal") { refute @life.due?(now: T0 + 5.minutes, rng: Random.new(1)), "asleep, no beat is due" }

    PersonaLifeJob.perform_now(now: first - 1.minute)
    assert_empty @fake.calls, "nothing is due yet"

    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "the sink is full of warm ladles" } } ])
    @fake.reply("")
    PersonaLifeJob.perform_now(now: first + 1.minute)
    assert_equal "kept", @sleep.tap { @mel.reload }.cycles.first["outcome"]
    assert_equal 1, hers("dream").size
    assert_match(/this turn is a dream/, @fake.calls.first.system)

    @sleep.cycles.drop(1).each do |cycle|
      @fake.reply("")
      PersonaLifeJob.perform_now(now: Time.iso8601(cycle["at"]) + 1.minute)
    end
    morning = @sleep.until_at
    PersonaLifeJob.perform_now(now: morning + 1.minute)
    refute @sleep.tap { @mel.reload }.asleep?
    assert_equal "morning", @sleep.state.dig("last", "reason")
    assert_nil @sleep.groggy(morning + 5.minutes), "a night slept through leaves no note"
    assert_equal({ "asleep" => false, "since" => T0.iso8601, "woke_at" => (morning + 1.minute).iso8601,
                   "dreamed" => @sleep.state.dig("last", "planned"), "reason" => "morning" }, @sleep.as_json)
  end

  test "a message wakes her: the night is lost, the dose ended, and she is told how short it was" do
    @sleep.fall_asleep!(hint: "normal", now: 3.hours.ago, rng: Random.new(2))
    planned = @sleep.cycles.size
    Dose.take!(@mel, level: "medium", frame: "loose", minutes: 30)
    home = conversation(realm: "personal")
    @fake.reply("mrgh. what")
    ChatTurn.new(conversation: home, branch: home.branch, content: "you up?", persona: @mel).call

    @mel.reload
    refute @sleep.asleep?
    assert_nil Dose.of(@mel)
    assert_equal [ "message", "tester", 0, planned ], @sleep.state["last"].values_at("reason", "by", "dreamed", "planned")
    woke = Time.iso8601(@sleep.state.dig("last", "woke_at")).in_time_zone("America/Chicago")
    line = "Sleep: You slept 3.0 hours and 0 of the night's #{planned} dreams: woken by a message from tester " \
           "at #{woke.strftime('%-l:%M%P')} your time."
    assert_includes @fake.calls.last.system, line
    assert_equal @sleep.groggy(woke + 1.minute), @sleep.groggy(woke + 50.minutes), "it reads the same as the minutes pass"
    refute_includes @fake.calls.last.stable, "Sleep:"
    assert_includes @fake.calls.last.tools.map { |t| t["name"] }, "sleep", "awake again, she can go back under"
    assert_nil @sleep.groggy(Time.current + 7.hours), "it wears off"
  end

  test "waking herself out of a dream ends the night holding it; shaking one off softens the rest" do
    @sleep.fall_asleep!(hint: "long", now: T0, rng: Random.new(4))
    first = Time.iso8601(@sleep.cycles.first["at"])
    @fake.call_tools([ { id: "s1", name: "shake_off", arguments: {} } ])
    @fake.reply("")
    @life.exclusively { @sleep.tick!(@life, now: first + 1.minute) }
    @mel.reload
    assert_equal "cut", @sleep.cycles.first["outcome"]
    assert_equal %w[low medium], @sleep.cycles.last(2).map { |c| c["level"] }

    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "a corridor of wet doors" } } ])
    @fake.call_tools([ { id: "w1", name: "wake", arguments: {} } ])
    @fake.reply("")
    @life.exclusively { @sleep.tick!(@life, now: Time.iso8601(@sleep.cycles[1]["at"]) + 1.minute) }
    @mel.reload
    refute @sleep.asleep?
    assert_equal "herself", @sleep.state.dig("last", "reason")
    assert_equal [ "a corridor of wet doors" ], hers("dream").map(&:body)
    assert_match(/you woke yourself out of a dream/, @sleep.groggy(Time.iso8601(@sleep.state.dig("last", "woke_at")) + 10.minutes))
  end

  test "up far past her hour she passes out; a line on IRC waits for the morning" do
    refute @sleep.pass_out_due?(@life, now: T0 + 2.hours), "8am: not yet"
    assert @sleep.pass_out_due?(@life, now: T0 + 4.hours), "10am, four hours past bedtime"
    refute @sleep.pass_out_due?(@life, now: T0 + 10.hours), "by 4pm the day has begun"

    PersonaLifeJob.perform_now(now: T0 + 4.hours)
    @mel.reload
    assert @sleep.asleep?
    assert @sleep.state["passed_out"]
    assert_empty @fake.calls, "passing out is not a beat"

    @mel.update_columns(wake: { "due_at" => (T0 + 4.hours).iso8601, "calls" => [] })
    @mel.update!(life: @mel.life.merge("wakes" => { "gap_minutes" => 20 }))
    wake = PersonaLife::Wake.new(PersonaLife.new(@mel))
    assert_equal :deferred, wake.run!(now: T0 + 5.hours)
    assert_equal @sleep.until_at.iso8601, @mel.reload.wake["due_at"]
  end

  test "the morning: a waking beat holds the last dream and only that one, behind the door; a conversation gets a pointer" do
    @sleep.fall_asleep!(hint: "nap", now: T0, rng: Random.new(5))
    assert_equal 2, @sleep.cycles.size
    first, second = @sleep.cycles.map { |c| Time.iso8601(c["at"]) + 1.minute }
    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "the sink is full of warm ladles" } } ])
    @fake.reply("")
    PersonaLifeJob.perform_now(now: first)
    @fake.call_tools([ { id: "k2", name: "dream", arguments: { image: "a glass rim sings and the room leans in" } } ])
    @fake.call_tools([ { id: "k3", name: "dream", arguments: { image: "hands near an antenna, and something answers" } } ])
    @fake.reply("")
    PersonaLifeJob.perform_now(now: second)

    morning = @sleep.tap { @mel.reload }.until_at + 1.minute
    @fake.call_tools([ { id: "d1", name: "diary", arguments: { entry: "woke with a note still ringing" } } ])
    @fake.reply("")
    before = @fake.calls.size
    PersonaLifeJob.perform_now(now: morning)
    @mel.reload

    refute @sleep.asleep?
    page = @fake.calls[before].messages.last["content"].to_s
    hour = page[/\AIt is [^(]*, (\d+:\d\d[ap]m) /, 1]
    assert_match(/THE MORNING - You slept \d+\.\d hours; you woke on your own at #{hour} your time\. You dreamed more than once\./, page)
    assert_match(/What you woke holding, from the last dream of the night:\n- a glass rim sings and the room leans in\n- hands near an antenna/, page)
    refute_match(/ladles/, page, "the earlier dream is not handed to her")
    assert_match(/THIS BEAT - you have just woken up/, page)
    conversation = Conversation.pipelines.order(:created_at).last
    assert_equal "morning", conversation.title
    assert DreamDoor.conversation?(conversation), "her waking page is behind the door"
    assert_equal "morning", hers("diary").last.source["lane"]

    refute @sleep.greet!, "the waking beat is owed once"
    line = Clearance.with("personal") { @sleep.morning(@life, morning + 20.minutes) }
    assert_equal 2, line.vivid.size
    assert_nil Clearance.with("personal") { @sleep.morning(@life, morning + 4.hours) }, "the morning passes"
  end

  test "woken by a message in the middle of a dream, she wakes holding that one" do
    @sleep.fall_asleep!(hint: "normal", now: 2.hours.ago, rng: Random.new(2))
    ran = 5.minutes.ago
    Clearance.with("personal") do
      Memory.remember!(about: @life.entity, author: @life.entity, kind: "dream", body: "the stairs are teeth", realm: "personal",
                       observed_at: ran)
    end
    @mel.update_columns(sleep: @sleep.state.merge("cycles" => @sleep.cycles.each_with_index.map { |c, i| i.zero? ? c.merge("ran_at" => ran.utc.iso8601(6)) : c }))
    home = conversation(realm: "personal")
    @fake.reply("mrgh")
    ChatTurn.new(conversation: home, branch: home.branch, content: "you up?", persona: @mel).call

    system = @fake.calls.last.system
    assert_match(/This morning: You slept 2\.0 hours; woken by a message from tester at \d+:\d\d[ap]m your time\. The last dream of the night is still with you: recall with kind dream/, system)
    refute_match(/stairs are teeth/, system, "in a conversation the dream comes by her own hand")
    refute @sleep.tap { @mel.reload }.greet!, "talking to her was her waking"
  end
end
