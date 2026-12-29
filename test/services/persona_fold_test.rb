require "test_helper"

# The fold (MELUZINA.md, "The fold"): what she keeps of her home conversation
# once a stretch of it has left living presence.
class PersonaFoldTest < ActiveSupport::TestCase
  LIFE = {
    "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
    "odds" => { "0-23" => 0.0 }, "min_gap_minutes" => 180, "dial" => "off",
    "fold" => { "instruction" => "THE FOLD. Keep what mattered, in your own words.", "about" => "principal:tester", "quiet_hours" => 6 }
  }.freeze
  T0 = Time.utc(2026, 11, 22, 6, 0)

  setup do
    @home = conversation(realm: "intimate")
    @mel = persona("mel")
    @mel.update!(life: LIFE.merge("home" => @home.id))
    @him = Entity.for_principal(@principal)
  end

  def fold(now)
    PersonaLife::Fold.new(PersonaLife.new(@mel.reload), now: now)
  end

  def say(role, text, at:, meta: {})
    branch = @home.branch
    node = MessageNode.append!(conversation: @home, parent_hash: branch.head_hash, role: role, content: text, meta: meta)
    node.update_columns(created_at: at)
    branch.advance!(node)
    node
  end

  def answer(kept, stand)
    @fake.reply(JSON.generate("kept" => kept, "where_things_stand" => stand))
  end

  def hers(kind)
    Clearance.with("intimate") { Observation.where(author_entity_id: @mel.memory_entity.id, kind: kind).order(:created_at).to_a }
  end

  test "a visit that has gone quiet is folded into memories she authors, at the home's realm" do
    say("user", "i gave the shed a back door", at: T0)
    say("assistant", "oh no. where does it go", at: T0 + 1.minute)
    last = say("user", "somewhere with ozone. goodnight", at: T0 + 2.minutes)

    refute fold(T0 + 3.hours).due?, "the visit may not be over"
    assert fold(T0 + 7.hours).due?

    answer([ "he gave the shed a back door. it goes somewhere with ozone." ], "the shed has a door and i don't know where it goes yet.")
    result = fold(T0 + 7.hours).run!
    assert_equal [ 3, 1 ], [ result.nodes, result.kept.size ]

    call = @fake.calls.last
    assert_includes call.system, "You are mel."
    assert_includes call.system, "THE FOLD."
    page = call.messages.last["content"]
    assert_match(/\[nov 22, 12:00am\] him: i gave the shed a back door/, page)
    assert_match(/\] you: oh no\. where does it go/, page)
    assert_empty Array(call.tools), "no tools: she answers in the shape asked"
    assert_equal false, PersonaLife::Fold::SCHEMA["additionalProperties"], "a provider refuses the schema without it"

    kept = hers("kept").sole
    assert_equal "he gave the shed a back door. it goes somewhere with ozone.", kept.body
    assert_equal [ "intimate", @him.id, @home.id, last.content_hash ], [ kept.realm, kept.entity_id, kept.conversation_id, kept.node_hash ]
    assert_equal({ "via" => "fold" }, kept.source)
    assert_equal last.created_at.to_i, kept.observed_at.to_i
    assert_equal "the shed has a door and i don't know where it goes yet.", hers("where_things_stand").sole.body

    refute fold(T0 + 8.hours).due?, "nothing new since the bookmark"
    assert_equal 0, Clearance.with("personal") { Observation.where(kind: "kept").count }, "out of sight below the home's realm"
  end

  test "the next fold starts after the last, knows what is already kept, and replaces where things stand" do
    say("user", "first night", at: T0)
    answer([ "the first night happened." ], "we left it at the first night.")
    fold(T0 + 7.hours).run!
    Clearance.with("intimate") do
      Memory.remember!(about: @him, body: "he said the hall should smell of creosote", realm: "intimate", author: @mel.memory_entity)
    end

    say("assistant", "rar =^.^=", at: T0 + 20.hours, meta: { "whisper" => true })
    say("user", "second night", at: T0 + 21.hours)
    answer([], "")
    result = fold(T0 + 30.hours).run!
    page = @fake.calls.last.messages.last["content"]
    refute_match(/first night\n|him: first night/, page.split("THE STRETCH").last, "already folded")
    assert_match(/you \(a whisper, unprompted\): rar/, page)
    assert_match(/ALREADY IN YOUR MEMORY.*the first night happened\..*creosote/m, page)
    assert_match(/WHERE THINGS STOOD.*we left it at the first night\./m, page)

    assert_empty result.kept, "a quiet stretch may keep nothing"
    stands = hers("where_things_stand")
    assert_equal [ "superseded", "current" ], stands.map(&:status)
    assert_equal "we left it at the first night.", stands.last.body, "nothing new said: the old one carries, and moves the bookmark"
    refute fold(T0 + 31.hours).due?
  end

  test "a visit that outgrows the window folds its oldest part and leaves the recent part live" do
    40.times { |i| say(i.even? ? "user" : "assistant", "line #{i} " + ("word " * 195), at: T0 + i.minutes) }
    refute fold(T0 + 45.minutes).due?, "40,000 characters: still inside what she can see, more or less"

    20.times { |i| say(i.even? ? "user" : "assistant", "line #{40 + i} " + ("word " * 195), at: T0 + (40 + i).minutes) }
    now = T0 + 65.minutes
    stretch = Clearance.with("intimate") { fold(now).stretch }
    assert_match(/\Aline 0 /, stretch.first.content)
    live = 60 - stretch.size
    assert_includes 30..33, live, "about a window's worth (32,000 characters) is left live"

    answer([ "a very long night of words." ], "still going.")
    fold(now).run!
    refute fold(now).due?, "what is left fits the window and the visit is not over"
    assert fold(now + 7.hours).due?, "until it is"
  end

  test "a person calls a visit over by hand: what is unfolded is folded now, with their note on how to keep it" do
    say("user", "one more to try later", at: T0)
    last = say("assistant", "hit me", at: T0 + 1.minute)
    now = T0 + 10.minutes
    refute fold(now).due?, "left alone, a visit this warm is not folded"
    assert_nil fold(now).run!

    answer([ "he tried something and it is finished." ], "nothing open from it.")
    result = fold(now).run!(close: true, guidance: "  This conversation is over.\n")
    assert_equal [ 2, last.content_hash ], [ result.nodes, result.through.content_hash ]
    page = @fake.calls.last.messages.last["content"]
    assert_includes page, "A NOTE ON THIS STRETCH (for this fold only):\nThis conversation is over.\n\nFold it:"
    assert_equal "nothing open from it.", hers("where_things_stand").sole.body
    assert_equal last.created_at.to_i, hers("kept").sole.observed_at.to_i, "dated to the stretch's last line, not to the closing"

    calls = @fake.calls.size
    assert_nil fold(now).run!(close: true), "nothing is left to close"
    assert_equal calls, @fake.calls.size

    say("user", "hello again", at: now + 1.minute)
    answer([], "still nothing.")
    fold(now + 2.minutes).run!(close: true)
    refute_includes @fake.calls.last.messages.last["content"], "A NOTE ON THIS STRETCH", "a note is for the one fold it came with"
  end

  test "an answer in the wrong shape keeps nothing and leaves the stretch for later" do
    say("user", "hello", at: T0)
    2.times { @fake.reply("not json at all") }
    assert_nil fold(T0 + 7.hours).run!
    assert_empty hers("kept") + hers("where_things_stand")
    assert Clearance.with("intimate") { fold(T0 + 8.hours).stretch.any? }
  end

  test "the job folds on the hour, beside the beat, and a persona with no fold is left alone" do
    say("user", "hello", at: T0)
    answer([ "he said hello." ], "hello was said.")
    PersonaLifeJob.new.perform(now: T0 + 7.hours + 20.minutes)
    assert_empty hers("kept"), "not this tick"
    PersonaLifeJob.new.perform(now: T0 + 8.hours)
    assert_equal [ "he said hello." ], hers("kept").map(&:body)

    @mel.update!(life: LIFE.except("fold").merge("home" => @home.id))
    say("user", "again", at: T0 + 9.hours)
    refute fold(T0 + 20.hours).due?
  end

  test "a fold config is checked" do
    @mel.life = LIFE.merge("fold" => { "about" => "principal:tester" })
    refute @mel.valid?
    @mel.life = LIFE.merge("fold" => LIFE["fold"].merge("about" => "jenner"))
    refute @mel.valid?
    @mel.life = LIFE.merge("fold" => LIFE["fold"].merge("quiet_hours" => 0))
    refute @mel.valid?
    @mel.life = LIFE.merge("fold" => LIFE["fold"].merge("every" => 3))
    refute @mel.valid?
  end

  # --- rooms (MELUZINA.md, "Rooms") ---------------------------------------

  def room(title)
    conversation(realm: "intimate").tap do |c|
      c.update!(title: title)
      PersonaLife.new(@mel.reload).open_room!(c)
    end
  end

  def say_in(room, role, text, at:, speaker: nil)
    branch = room.branch
    node = MessageNode.append!(conversation: room, parent_hash: branch.head_hash, role: role, content: text, speaker: speaker)
    node.update_columns(created_at: at)
    branch.advance!(node)
    node
  end

  test "a room is folded by itself: its own bookmark and its own where things stand" do
    say("user", "ordinary tuesday", at: T0)
    answer([ "an ordinary tuesday." ], "nothing open at home.")
    fold(T0 + 7.hours).run!

    shed = room("the shed")
    last = say_in(shed, "user", "the door opens on a salt marsh", at: T0 + 8.hours)
    life = PersonaLife.new(@mel.reload)
    home_fold, shed_fold = PersonaLife::Fold.all(life, now: T0 + 15.hours)
    assert shed_fold.room?
    refute home_fold.due?, "the room's lines are not the home's"
    assert shed_fold.due?

    answer([ "in the shed, the door opened on a salt marsh." ], "we are standing at the marsh's edge.")
    result = shed_fold.run!
    page = @fake.calls.last.messages.last["content"]
    assert_match(/WHERE THIS WAS: a room of its own.*: the shed\./, page)
    refute_match(/WHERE THINGS STOOD/, page, "the home's is not this room's")
    refute_match(/ordinary tuesday\n|him: ordinary tuesday/, page)
    assert_equal({ "via" => "fold", "room" => shed.id, "title" => "the shed" }, result.stand.source)
    assert_equal [ shed.id, last.content_hash ], [ result.kept.sole.conversation_id, result.kept.sole.node_hash ]

    stands = hers("where_things_stand")
    assert_equal %w[current current], stands.map(&:status), "neither replaced the other"

    say("user", "wednesday then", at: T0 + 20.hours)
    answer([], "wednesday is open.")
    fold(T0 + 30.hours).run!
    page = @fake.calls.last.messages.last["content"]
    assert_match(/WHERE THINGS STOOD.*nothing open at home\./m, page, "the home picks up its own thread")
    assert_equal "we are standing at the marsh's edge.",
                 hers("where_things_stand").select(&:current?).find { |o| o.source["room"] }.body
    refute PersonaLife::Fold.new(life, now: T0 + 30.hours, room: shed).due?, "nothing new in the shed"
  end

  def logging(name = "mel-rooms", realm: "intimate")
    @mel.update!(life: @mel.life.merge("fold" => LIFE["fold"].merge("log" => name)))
    Clearance.with("intimate") do
      Records.create_collection({ "name" => name, "key" => "chunk", "description" => "her rooms, word for word", "realm" => realm },
                                owner: @principal)
    end
  end

  def logged(collection)
    Clearance.with("intimate") { collection.records.live.order(:observed_at).to_a }
  end

  test "a guest's line in her room is folded and logged under the guest's name, never as hers" do
    log = logging
    persona("vex").update!(name: "Vex")
    shed = room("the shed")
    say_in(shed, "user", "everyone, the marsh", at: T0 + 8.hours)
    say_in(shed, "assistant", "shoes off.", at: T0 + 8.hours + 1.minute, speaker: "mel")
    say_in(shed, "assistant", "I keep mine on.", at: T0 + 8.hours + 2.minutes, speaker: "vex")
    answer([ "Vex kept her shoes on at the marsh." ], "at the marsh, with Vex.")
    PersonaLife::Fold.new(PersonaLife.new(@mel.reload), now: T0 + 20.hours, room: shed).run!

    page = @fake.calls.last.messages.last["content"]
    assert_match(/\] you: shoes off\./, page)
    assert_match(/\] Vex: I keep mine on\./, page)
    assert_match(/you \(Nov 22, 2026 8:01am\): shoes off\.\nVex \(Nov 22, 2026 8:02am\): I keep mine on\.\z/, logged(log).sole.data["text"])
  end

  test "a folded room is also kept word for word, in passages she can search; her home is not" do
    log = logging
    say("user", "ordinary tuesday", at: T0)
    answer([ "an ordinary tuesday." ], "nothing open at home.")
    fold(T0 + 7.hours).run!
    assert_empty logged(log), "the home is her everyday talk"

    shed = room("the shed")
    say_in(shed, "user", "the door opens on a salt marsh", at: T0 + 8.hours)
    say_in(shed, "assistant", "then we take our shoes off.   ", at: T0 + 8.hours + 1.minute)
    say_in(shed, "user", "x" * 1700, at: T0 + 8.hours + 2.minutes)
    last = say_in(shed, "user", "back again", at: T0 + 12.hours)
    life = PersonaLife.new(@mel.reload)
    answer([ "the marsh." ], "barefoot at the marsh.")
    PersonaLife::Fold.new(life, now: T0 + 20.hours, room: shed).run!

    first, long, later = logged(log)
    assert_equal "the shed (one of your rooms with him), Nov 22, 2026:\n" \
                 "him (Nov 22, 2026 8:00am): the door opens on a salt marsh\n" \
                 "you (Nov 22, 2026 8:01am): then we take our shoes off.", first.data["text"]
    assert_equal [ "room", "the shed", (T0 + 8.hours).iso8601, (T0 + 8.hours + 1.minute).iso8601 ],
                 first.data.values_at("kind", "room", "started_at", "ended_at")
    assert_includes long.data["text"], "x" * 1700, "a long line is kept whole, in a passage of its own"
    assert_match(/him \(Nov 22, 2026 12:00pm\): back again\z/, later.data["text"], "a gap of quiet starts a new passage")
    assert_equal [ "intimate", "fold", @principal.id ], [ later.realm, later.surface, later.written_by_id ]
    assert_equal({ "via" => "fold", "conversation" => shed.id, "node" => last.content_hash }, JSON.parse(later.source))

    say_in(shed, "user", "one more", at: T0 + 30.hours)
    answer([], "still there.")
    PersonaLife::Fold.new(life, now: T0 + 40.hours, room: shed).run!
    assert_equal 4, logged(log).size, "a later fold adds its own stretch and rewrites nothing"
  end

  test "a log that cannot take a room's words never stops the fold" do
    low = logging("mel-low", realm: "personal")
    shed = room("the shed")
    say_in(shed, "user", "the door opens on a salt marsh", at: T0)
    life = PersonaLife.new(@mel.reload)
    answer([ "the marsh." ], "at the marsh.")
    assert PersonaLife::Fold.new(life, now: T0 + 7.hours, room: shed).run!
    assert_empty logged(low), "a collection kept below the room is not written to"

    @mel.update!(life: @mel.life.merge("fold" => LIFE["fold"].merge("log" => "not-there")))
    say_in(shed, "user", "again", at: T0 + 8.hours)
    answer([], "still at the marsh.")
    assert PersonaLife::Fold.new(PersonaLife.new(@mel.reload), now: T0 + 15.hours, room: shed).run!

    assert_includes PersonaLife::Fold.problems("instruction" => "x", "log" => "Not A Name"), "life.fold.log is a record collection's name"
    assert_empty PersonaLife::Fold.problems("instruction" => "x", "log" => "mel-rooms")
  end

  test "her rooms are listed with her life, kept across a push, and closed without losing anything" do
    shed = room("the shed")
    say_in(shed, "user", "hello shed", at: T0)
    life = PersonaLife.new(@mel.reload)
    listed = Clearance.with("intimate") { life.as_json["rooms"] }
    assert_equal [ [ shed.id, "the shed" ] ], listed.map { |r| r.values_at("conversation", "title") }
    assert_nil Clearance.with("personal") { life.as_json["rooms"] }, "out of sight below the room's realm"

    assert_raises(PersonaLife::Invalid) { life.open_room!(@home) }
    life.close_room!(shed.id)
    assert_empty PersonaLife.new(@mel.reload).rooms
    assert Conversation.exists?(shed.id)
  end
end
