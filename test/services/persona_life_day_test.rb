require "test_helper"

# Her day (MELUZINA.md, "The day"): what today leans to, which her lane
# beats go back to until she next sleeps, and the routines she keeps, each
# brought by a beat of her own in its hours.
class PersonaLifeDayTest < ActiveSupport::TestCase
  LANES = { "kitchen" => [ "She is cooking something." ], "cats" => [ "One cat crime." ], "book" => [ "The book." ],
            "rig" => [ "The save." ], "out" => [ "Outside." ], "music" => [ "An album." ] }.freeze
  LIFE = {
    "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
    "odds" => { "0-5" => 0.2, "6-23" => 0.05 }, "min_gap_minutes" => 90, "dial" => "off",
    "beats" => LANES, "bent" => { "lanes" => %w[book rig kitchen], "share" => 1.0 }, "routines" => { "max" => 2 }
  }.freeze
  NOW = Time.utc(2026, 12, 16, 8) # 2am in Chicago

  setup do
    @mel = persona("mel")
    @mel.update!(life: LIFE)
    @life = PersonaLife.new(@mel)
  end

  def personal(&) = Clearance.with("personal", &)

  def life = PersonaLife.new(@mel.reload)

  def beat(*calls, at: NOW, rng: Random.new(1))
    @fake.call_tools([ *calls, { id: "d1", name: "diary", arguments: { entry: "did a thing #{SecureRandom.hex(3)}" } } ])
    @fake.reply("")
    before = @fake.calls.size
    life.beat!(now: at, rng: rng)
    @fake.calls[before]
  end

  def page(call) = call.messages.last["content"].to_s

  def lanes_written = personal { life.diary(20).reverse.map { |o| o.source["lane"] } }

  test "a life's bent and routines are checked" do
    assert_empty PersonaLife.problems(LIFE)
    assert_match(/not among its beats/, PersonaLife.problems(LIFE.merge("bent" => { "lanes" => %w[attic] })).join)
    assert_match(/share/, PersonaLife.problems(LIFE.merge("bent" => { "share" => 2 })).join)
    assert_match(/needs life.beats/, PersonaLife.problems(LIFE.except("beats").merge("bent" => {})).join)
    assert_match(/routines.max/, PersonaLife.problems(LIFE.merge("routines" => { "max" => 40 })).join)
  end

  test "a life with neither has neither tool and draws as it always did" do
    @mel.update!(life: LIFE.except("bent", "routines"))
    call = beat
    assert_empty call.tools.map { |t| t["name"] } & %w[bent routine]
    refute_match(/bent|routine/i, page(call))
  end

  test "she says what today is for, and her lane beats go back to it" do
    first = beat({ id: "b1", name: "bent", arguments: { lanes: %w[book], note: "the heist chapter won't let go" } })
    assert_includes first.tools.map { |t| t["name"] }, "bent"
    assert_equal %w[book rig kitchen], first.tools.find { |t| t["name"] == "bent" }.dig("input_schema", "properties", "lanes", "items", "enum")
    assert_match(/Today has no bent/, page(first))
    personal { assert_equal %w[book], life.bent.leaning(NOW) }

    second = beat(at: NOW + 2.hours)
    assert_match(/THIS BEAT - book, which you said today is for \("the heist chapter won't let go"\)/, page(second))
    assert_match(/What the place is: The book\./, page(second))
    refute_match(/drawn at random/, page(second))
    third = beat(at: NOW + 4.hours)
    assert_match(/THIS BEAT - book/, page(third), "though the lane was just used")
    assert_equal %w[book book], lanes_written.last(2)

    travel_to(NOW + 5.hours) { personal { assert_match(/What today is for, by your own say: book \(the heist chapter/, life.render) } }
  end

  test "with two, a beat goes to the one she was not just in" do
    beat({ id: "b1", name: "bent", arguments: { lanes: %w[book rig] } })
    4.times { |i| beat(at: NOW + (i + 1) * 2.hours, rng: Random.new(i)) }
    drawn = lanes_written.last(4)
    assert_equal %w[book rig], drawn.uniq.sort
    drawn.each_cons(2) { |a, b| assert_not_equal a, b }
  end

  test "only a share of her lane beats go back, and a bent of no lanes lets the day go" do
    @mel.update!(life: LIFE.merge("bent" => { "share" => 0.5 }))
    beat({ id: "b1", name: "bent", arguments: { lanes: %w[book] } })
    12.times { |i| beat(at: NOW + (i + 1) * 2.hours, rng: Random.new(i)) }
    back = lanes_written.last(12).count("book")
    assert_operator back, :>=, 3
    assert_operator back, :<, 12

    beat({ id: "b2", name: "bent", arguments: { lanes: [] } }, at: NOW + 27.hours)
    personal { assert_empty life.bent.leaning(NOW + 27.hours) }
  end

  test "a bent is refused a lane a day cannot lean to, or a third" do
    personal do
      Current.set(surface: "test") do
        assert_raises(PersonaLife::Invalid) { @life.bent.set!(lanes: %w[cats]) }
        assert_raises(PersonaLife::Invalid) { @life.bent.set!(lanes: %w[book rig kitchen]) }
      end
    end
  end

  test "it lasts until she next sleeps" do
    @mel.update!(life: LIFE.merge("sleep" => { "bedtime" => 6 }))
    @mel.update_columns(sleep: { "last" => { "since" => (NOW - 10.hours).iso8601, "woke_at" => (NOW - 5.hours).iso8601,
                                             "planned" => 0, "dreamed" => 0, "reason" => "morning", "greeted" => true } })
    beat({ id: "b1", name: "bent", arguments: { lanes: %w[rig] } })
    personal { assert_equal %w[rig], life.bent.leaning(NOW + 3.hours) }

    @mel.update_columns(sleep: { "last" => { "since" => (NOW + 4.hours).iso8601, "woke_at" => (NOW + 12.hours).iso8601,
                                             "planned" => 0, "dreamed" => 0, "reason" => "morning", "greeted" => true } })
    personal { assert_empty life.bent.leaning(NOW + 16.hours) }
    assert_match(/Today has no bent/, page(beat(at: NOW + 16.hours)))
  end

  test "the morning is one beat, and asks what the day is for" do
    @mel.update!(life: LIFE.merge("sleep" => { "bedtime" => 6 }))
    @mel.update_columns(sleep: { "last" => { "since" => (NOW - 8.hours).iso8601, "woke_at" => (NOW - 1.minute).iso8601,
                                             "planned" => 0, "dreamed" => 0, "reason" => "morning", "greeted" => true } })
    first = beat
    assert_match(/you have just woken up/, page(first))
    assert_match(/THE DAY - if today is for something, say so with bent: one or two of book, rig, kitchen/, page(first))

    second = beat(at: NOW + 100.minutes)
    refute_match(/you have just woken up/, page(second))
    assert_match(/THE MORNING/, page(second), "what the night left is still read")
    assert_equal "morning", lanes_written.first
    assert_not_equal "morning", lanes_written.last
  end

  test "she makes a routine, and a beat in its hours is that routine, once a day" do
    made = beat({ id: "r1", name: "routine", arguments: { action: "set", what: "tea and the crossword", from: 3, to: 4, lane: "kitchen" } })
    assert_match(/You keep no routines/, page(made))
    routine = personal { life.routines.all.sole }
    assert_equal({ "when" => "hours", "from" => 3, "to" => 4, "lane" => "kitchen" }, routine.source)

    early = beat(at: NOW + 30.minutes) # 2:30am
    refute_match(/a routine of yours/, page(early))
    assert_match(/YOUR ROUTINES.*\n- \[#{routine.id}\] tea and the crossword - between 3am and 5am \(kitchen\)$/, page(early))

    there = beat(at: NOW + 90.minutes) # 3:30am
    assert_match(/THIS BEAT - a routine of yours: "tea and the crossword" \(between 3am and 5am\)/, page(there))
    assert_match(/Where it is: She is cooking something\./, page(there))
    assert_equal "kitchen", lanes_written.last

    again = beat(at: NOW + 150.minutes) # 4:30am, the same day's hours
    refute_match(/THIS BEAT - a routine of yours/, page(again))
    assert_match(/tea and the crossword.*; met today/, page(again))

    tomorrow = beat(at: NOW + 1.day + 90.minutes)
    assert_match(/THIS BEAT - a routine of yours/, page(tomorrow))
    personal { assert_match(/Routines you keep.*\n  - tea and the crossword, between 3am and 5am/, life.render) }
  end

  test "a routine due lifts the chance of a beat, and comes after an errand" do
    personal do
      Current.set(surface: "test") do
        @life.routines.set!(what: "a walk round the block", from: 14, at: NOW - 1.day)
        afternoon = Time.utc(2026, 12, 16, 20, 15) # 2:15pm
        roll = Struct.new(:value) { def rand(*) = value }
        assert life.due?(now: afternoon, rng: roll.new(0.2)), "0.05 at that hour, without it"
        assert_not life.due?(now: afternoon + 1.hour, rng: roll.new(0.2))

        @life.errands.promise!("write the note", at: NOW)
      end
    end
    first = beat(at: Time.utc(2026, 12, 16, 20, 15))
    assert_match(/something you said you'd go and do/, page(first))
    assert_equal "errand", lanes_written.last
  end

  test "a routine with no lane is its own beat; she keeps only so many, changes one and drops one" do
    walk = personal { Current.set(surface: "test") { @life.routines.set!(what: "a walk round the block", from: 23, to: 2) } }
    call = beat({ id: "r1", name: "routine", arguments: { action: "set", id: walk.id, what: "a walk to the bayou", from: 1 } },
                { id: "r2", name: "routine", arguments: { action: "set", what: "the paper", from: 15 } },
                { id: "r3", name: "routine", arguments: { action: "set", what: "one more", from: 9 } })
    assert_match(/THIS BEAT - a routine of yours: "a walk round the block" \(between 11pm and 3am\)/, page(call))
    assert_equal "routine", lanes_written.last
    kept = personal { life.routines.all }
    assert_equal [ "a walk to the bayou", "the paper" ], kept.map(&:body)
    assert_equal "around 1am", personal { life.routines.when_words(kept.first) }

    beat({ id: "r4", name: "routine", arguments: { action: "drop", id: kept.last.id } }, at: NOW + 6.hours)
    assert_equal [ "a walk to the bayou" ], personal { life.routines.all.map(&:body) }
  end

  test "a waking routine is the first beat after her morning" do
    @mel.update!(life: LIFE.merge("sleep" => { "bedtime" => 6 }))
    @mel.update_columns(sleep: { "last" => { "since" => (NOW - 8.hours).iso8601, "woke_at" => (NOW - 1.minute).iso8601,
                                             "planned" => 0, "dreamed" => 0, "reason" => "morning", "greeted" => true } })
    personal { Current.set(surface: "test") { life.routines.set!(what: "coffee on the step", at_waking: true, at: NOW - 2.days) } }
    assert_match(/you have just woken up/, page(beat))
    second = beat(at: NOW + 100.minutes)
    assert_match(/THIS BEAT - a routine of yours: "coffee on the step" \(when you wake\)/, page(second))
    refute_match(/THIS BEAT - a routine of yours/, page(beat(at: NOW + 200.minutes)))
  end
end
