require "test_helper"

# A persona woken by being spoken to on hob's IRC (IRC.md, "Woken"): a line
# that names her agent, or a DM to it, queues one beat soon after, within a
# gap and a daily count, at a realm her life is kept at.
class PersonaLifeWakeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  WAKES = { "gap_minutes" => 20, "per_day" => 8, "delay_minutes" => 3 }.freeze
  LIFE = { "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
           "odds" => { "0-23" => 1.0 }, "min_gap_minutes" => 180, "wakes" => WAKES }.freeze
  NOW = Time.utc(2026, 11, 24, 15, 0)

  setup do
    travel_to NOW
    native_capabilities!
    @person = Principal.find_or_create_by!(name: "jenner") { |p| p.kind = "human"; p.max_clearance = "intimate" }
    @meluzina, = agent("meluzina", clearance: "personal")
    @twilight, = agent("twilight", clearance: "personal")
    @skipsy, = agent("skipsy", clearance: "personal")
    @twilights, = agent("twilights", clearance: "personal")
    [ @meluzina, @twilight, @skipsy, @twilights ].each { |a| policy!(a, "irc.*", "allow") }
    @mel = persona("mel")
    @mel.update!(life: LIFE, tools: { "agent" => "meluzina" })
    @twi = persona("twi")
    @twi.update!(life: LIFE, tools: { "agent" => "twilight" })
    [ @meluzina, @twilight, @skipsy, @twilights ].each { |a| on(a) { Irc.join(a, "#garden") } }
  end

  def on(who, realm: "personal", &) = as(who, realm: realm, &)

  def say(who, to, body, realm: "personal")
    on(who, realm: realm) { Irc.say(who, to: to, body: body) }
  end

  def wake_jobs
    enqueued_jobs.select { |job| job["job_class"] == "PersonaWakeJob" || job[:job] == PersonaWakeJob }
  end

  def woken?(persona)
    wake_jobs.any? { |job| job[:args] == [ persona.id ] } && persona.reload.wake["due_at"].present?
  end

  # Runs queued wakes in the order they come due, the clock following them.
  def drain!(limit: 40)
    ran = 0
    while (job = wake_jobs.min_by { |j| j[:at].to_f })
      enqueued_jobs.delete(job)
      at = job[:at] && Time.zone.at(job[:at])
      travel_to(at) if at && at > Time.current
      PersonaWakeJob.perform_now(*ActiveJob::Arguments.deserialize(job[:args]))
      ran += 1
      flunk "wakes never settled" if ran > limit
    end
    ran
  end

  def answer(body = "meluzina twilight: here")
    @fake.call_tools([ { id: "r1", name: "irc_read", arguments: { target: "#garden" } } ])
    @fake.call_tools([ { id: "s1", name: "irc_say", arguments: { to: "#garden", body: body } } ])
    @fake.reply("")
  end

  test "wakes are checked" do
    assert @mel.update(life: LIFE.merge("wakes" => {})), "the defaults read"
    assert_not @mel.update(life: LIFE.merge("wakes" => 5))
    assert_includes @mel.errors[:life].join, "life.wakes is {"
    assert_not @mel.update(life: LIFE.merge("wakes" => { "gap_minutes" => 1 }))
    assert_includes @mel.errors[:life].join, "gap_minutes is a whole number from 5 to 1440"
    assert_not @mel.update(life: LIFE.merge("wakes" => { "per_day" => 0 }))
    assert_includes @mel.errors[:life].join, "per_day is a whole number from 1 to 48"
    assert_not @mel.update(life: LIFE.merge("wakes" => { "delay_minutes" => "3" }))
    assert_includes @mel.errors[:life].join, "delay_minutes is a whole number"
    assert_not @mel.update(life: LIFE.merge("wakes" => { "snooze" => 3 }))
    assert_includes @mel.errors[:life].join, "unknown keys: snooze"
  end

  test "a name is matched as a word, any case" do
    assert PersonaLife::Wake.names?("Twilight: you there?", "twilight")
    assert PersonaLife::Wake.names?("ask twilight_2.", "twilight_2")
    refute PersonaLife::Wake.names?("the twilights are long", "twilight")
    refute PersonaLife::Wake.names?("twilight_2 knows", "twilight")
    refute PersonaLife::Wake.names?("ask twilight_2", "twilight_")
  end

  test "a line in a channel wakes only the persona it names, after the delay" do
    say(@skipsy, "#garden", "twilights, is twilight about?")
    assert woken?(@twi)
    refute woken?(@mel), "not named"
    assert_equal 1, wake_jobs.size, "twilights is no persona's agent; skipsy is the sender"
    assert_equal NOW + 3.minutes, Time.zone.at(wake_jobs.sole[:at])

    say(@meluzina, "#garden", "meluzina here, talking about myself")
    assert_equal 1, wake_jobs.size, "a line never wakes its own sender"
  end

  test "a DM wakes its other end" do
    say(@skipsy, "twilight", "hello you")
    assert woken?(@twi)
    assert_equal 1, wake_jobs.size
  end

  test "lines within the delay join one wake, and its page names who and where, never what" do
    say(@skipsy, "#garden", "twilight: the quince took")
    say(@skipsy, "#garden", "twilight, did you hear")
    say(@meluzina, "twilight", "psst")
    assert_equal 1, wake_jobs.size

    answer("here")
    assert_equal 1, drain!
    page = @fake.calls.first.messages.last["content"].to_s
    assert_match(/WOKEN - .*your name came up in #garden and meluzina wrote to you\./, page)
    refute_match(/skipsy/, page.slice(/WOKEN - .*/), "a room's callers are not listed: a list is read as answers owed")
    refute_match(/THIS VISIT/, page, "no life.irc, no visit")
    refute_match(/quince|did you hear|psst/, page, "the lines reach her through irc_read, as data")
    refute_match(/THIS BEAT \(drawn at random/, page, "a wake draws no lane")
    names = @fake.calls.first.tools.map { |t| t["name"] }
    assert_equal %w[diary set_mood], names & PersonaLife::Tools::DEFS.map { |d| d["name"] }, "no chew, no whisper"
    assert_includes names, "irc_say"
    assert_equal [ "twilight", "here" ], IrcLine.spoken.in_order.last.then { |l| [ l.nick, l.body ] }
    assert_equal({ "last_at" => NOW.advance(minutes: 3).utc.iso8601, "woken" => [ NOW.advance(minutes: 3).utc.iso8601 ],
                   "streak" => 1 }, @twi.reload.wake)
  end

  test "with life.irc a wake is a visit: a stance drawn, her sheet, and only so many lines" do
    assert_not @twi.update(life: LIFE.merge("irc" => { "lines" => 0 }))
    assert_includes @twi.errors[:life].join, "life.irc.lines is a whole number from 1 to 10"
    assert_not @twi.update(life: LIFE.merge("irc" => { "stances" => [] }))
    assert_not @twi.update(life: LIFE.merge("irc" => { "mood" => "x" }))
    @twi.update!(life: LIFE.merge("irc" => { "lines" => 2, "sheet" => "lowercase. hates saucers.",
                                              "stances" => [ "Lurk." ] }))
    say(@skipsy, "#garden", "twilight: the quince took")

    @fake.call_tools([ { id: "s1", name: "irc_say", arguments: { to: "#garden", body: "one\ntwo\nthree" } } ])
    @fake.call_tools([ { id: "s2", name: "irc_say", arguments: { to: "#garden", body: "one" } } ])
    @fake.call_tools([ { id: "s3", name: "irc_say", arguments: { to: "#garden", body: "two\nthree" } } ])
    @fake.reply("")
    assert_equal 1, drain!

    page = @fake.calls.first.messages.last["content"].to_s
    assert_match(/THIS VISIT \(drawn at random.*\): Lurk\.\nYou have (1 line|2 lines) to say on IRC this visit/, page)
    assert_match(/HOW YOU ARE ON IRC .*:\nlowercase\. hates saucers\./, page)
    said = IrcLine.spoken.where(nick: "twilight").in_order.map(&:body)
    assert_equal [ "one" ], said, "three is over either draw; one fits; two more is over what is left"
    assert_nil Current.irc_lines, "the allowance is the beat's alone"
  end

  test "a wake waits its delay and some of its jitter" do
    @twi.update!(life: LIFE.merge("wakes" => WAKES.merge("delay_minutes" => 1, "jitter_minutes" => 10)))
    say(@skipsy, "#garden", "twilight: hi")
    at = Time.zone.at(wake_jobs.sole[:at])
    assert_operator at, :>=, NOW + 1.minute
    assert_operator at, :<=, NOW + 11.minutes
    assert_not @twi.update(life: LIFE.merge("wakes" => { "jitter_minutes" => 61 }))
  end

  test "a line that names nobody is overheard by a few of the room, when the room says so, and not for ever" do
    say(@skipsy, "#garden", "anyone know a slow engine")
    assert_empty wake_jobs, "no overhearing unless the room has it"

    garden = Clearance.with("personal") { IrcChannel.find_by!(name: "#garden") }
    garden.update!(pulse: { "host" => "mel", "overhear" => 1 })
    assert_not garden.update(pulse: { "host" => "mel", "overhear" => 4 })
    garden.reload
    say(@skipsy, "#garden", "anyone know a slow engine")
    assert_equal 1, wake_jobs.size, "one of the two living personas there"
    woken = [ @mel, @twi ].find { |persona| persona.reload.wake["due_at"] }
    assert woken.wake["calls"].sole["overheard"]

    say(@skipsy, "#garden", "anyone at all")
    assert_equal 2, wake_jobs.size, "the other; the first already has a wake pending"
    say(@skipsy, "#garden", "hello?")
    assert_equal 2, wake_jobs.size, "nobody is left free"

    answer("i do")
    drain!(limit: 4)
    page = @fake.calls.first.messages.last["content"].to_s
    assert_match(/WOKEN - .*you were around in #garden when someone spoke to the room\./, page)
    refute_match(/your name came up/, page)

    garden.update_columns(pulse_state: { "overheard" => Array.new(Irc::Pulse::OVERHEARD_PER_HOUR) { Time.current.utc.iso8601 } })
    travel 30.minutes
    before = wake_jobs.size
    say(@skipsy, "#garden", "and now?")
    assert_equal before, wake_jobs.size, "the room's hour of overhearing is spent"
  end

  test "a life kept to a room's company runs only while the room has some" do
    kept = LIFE.merge("company" => { "room" => "#garden", "minutes" => 30 })
    assert_not @twi.update(life: kept.merge("company" => { "room" => "garden" }))
    assert_not @twi.update(life: kept.merge("company" => { "room" => "#garden", "minutes" => 2 }))
    [ @mel, @twi ].each { |persona| persona.update!(life: kept) }
    garden = Clearance.with("personal") { IrcChannel.find_by!(name: "#garden") }
    garden.update!(pulse: { "host" => "mel", "overhear" => 2 })
    company = -> { Irc::Company.new(garden.reload) }
    due = -> { Clearance.with("personal") { PersonaLife.new(@twi.reload).due?(now: Time.current) } }

    assert company.call.away?
    assert_not due.call, "no scheduled beat in an empty room"
    say(@meluzina, "#garden", "twilight: anyone?")
    say(@meluzina, "#garden", "anyone at all")
    assert_empty wake_jobs, "one kept to the room is not its company, named or overheard"
    assert_equal :no_company, Clearance.with("personal") { Irc::Pulse.new(garden.reload).beat! }

    Current.set(woken: true) { say(@skipsy, "#garden", "twilight: answering") }
    assert company.call.away?, "what a wake said is not company"
    assert_empty wake_jobs

    say(@skipsy, "#garden", "twilight: i came by")
    assert_not company.call.away?
    assert woken?(@twi)
    assert due.call
    assert(enqueued_jobs.any? { |job| job[:job] == IrcPulseJob }, "company arriving runs the pulse")

    travel 31.minutes
    assert company.call.away?
    assert_equal "her room has no company", PersonaLife::Wake.new(PersonaLife.new(@twi.reload)).run!
    assert_empty @fake.calls
    assert_not due.call

    assert Clearance.with("personal") { company.call.here! }, "a person reading it"
    assert_not Clearance.with("personal") { company.call.here! }, "already here"
    assert due.call
  end

  test "a burst: the first wakes of a run come minutes apart, then her gap and the backoff" do
    wake = PersonaLife::Wake.new(PersonaLife.new(@twi))
    assert_equal [ 20, 20, 40, 80 ], (0..3).map { |n| wake.gap_after(n) / 60 }, "no burst is the old pace"

    @twi.update!(life: LIFE.merge("wakes" => WAKES.merge("burst" => 2, "burst_minutes" => 2)))
    wake = PersonaLife::Wake.new(PersonaLife.new(@twi.reload))
    assert_equal [ 2, 2, 20, 20, 40, 80 ], (0..5).map { |n| wake.gap_after(n) / 60 }

    say(@skipsy, "#garden", "twilight: one")
    answer("one back")
    assert_equal 1, drain!
    first = Time.current
    say(@skipsy, "#garden", "twilight: two")
    answer("two back")
    assert_equal 1, drain!
    assert_operator Time.current - first, :<=, 5.minutes, "the second comes inside the burst, not a gap later"
    assert_equal 2, @twi.reload.wake["streak"]
  end

  test "a wake whose lines she already read is dropped" do
    say(@skipsy, "#garden", "twilight: hi")
    on(@twilight) { Irc.read(@twilight, target: "#garden") }
    assert_equal 1, drain!
    assert_empty @fake.calls
    assert_empty @twi.reload.wake
  end

  test "a wake inside her gap waits for its end, and a scheduled beat keeps the wakes' gap" do
    Clearance.with("personal") { PersonaLife.new(@twi).write_diary!("a beat of her own", at: NOW - 10.minutes) }
    say(@skipsy, "#garden", "twilight?")
    answer("here")
    assert_equal 2, drain!, "deferred once, then run"
    assert_equal NOW + 10.minutes, Time.current
    assert_equal 1, @twi.reload.wake["woken"].size

    life = PersonaLife.new(@twi.reload)
    Clearance.with("personal") { life.mine("diary").update_all(observed_at: NOW - 1.day) }
    refute Clearance.with("personal") { life.due?(now: Time.current + 10.minutes, rng: Random.new(1)) },
           "within the wakes' gap of a wake, though the wake wrote no diary"
    assert Clearance.with("personal") { life.due?(now: Time.current + 21.minutes, rng: Random.new(1)) }
  end

  test "a wake's diary entry is marked, and counts toward the scheduled gap" do
    say(@skipsy, "#garden", "twilight?")
    @fake.call_tools([ { id: "d1", name: "diary", arguments: { entry: "skipsy called up the stairs." } } ])
    @fake.reply("")
    drain!
    life = PersonaLife.new(@twi.reload)
    entry = Clearance.with("personal") { life.diary.first }
    assert_equal({ "wake" => true }, entry.source)
    assert_equal true, Clearance.with("personal") { life.as_json }["diary"].last["wake"]
    refute Clearance.with("personal") { life.due?(now: Time.current + 1.hour, rng: Random.new(1)) }, "inside min_gap"
  end

  test "no wakes without life.wakes" do
    @twi.update!(life: LIFE.except("wakes"))
    say(@skipsy, "#garden", "twilight!")
    say(@skipsy, "twilight", "twilight!")
    assert_empty wake_jobs
  end

  test "two personas talking stop at the day's count" do
    wakes = { "gap_minutes" => 5, "per_day" => 3, "delay_minutes" => 1 }
    [ @mel, @twi ].each { |p| p.update!(life: LIFE.merge("wakes" => wakes)) }
    10.times { answer }
    say(@skipsy, "#garden", "twilight, ask mel")
    drain!

    assert_empty wake_jobs, "it settled"
    assert_equal 3, @mel.reload.wake["woken"].size
    assert_equal 3, @twi.reload.wake["woken"].size
    assert_equal 7, IrcLine.spoken.count, "skipsy's line and three answers each"
  end

  test "wakes in a row wait longer each time, up to eight gaps; a rest ends the run" do
    wake = PersonaLife::Wake.new(PersonaLife.new(@twi))
    assert_equal [ 20, 20, 40, 80, 160, 160 ], (0..5).map { |run| wake.gap_after(run) / 60 }
    @twi.update!(life: LIFE.merge("wakes" => WAKES.merge("backoff" => 1)))
    assert_equal [ 20, 20 ], [ 0, 5 ].map { |run| PersonaLife::Wake.new(PersonaLife.new(@twi)).gap_after(run) / 60 }
    @twi.update!(life: LIFE)

    at = []
    4.times do
      say(@skipsy, "#garden", "twilight, again")
      answer("here")
      drain!
      at << Time.current
    end
    assert_equal [ 3, 23, 63, 143 ], at.map { |t| ((t - NOW) / 60).round }, "the gap, then twice it, then four times"
    assert_equal 4, @twi.reload.wake["streak"]

    travel 6.hours
    say(@skipsy, "#garden", "twilight, morning")
    answer("here")
    assert_equal 1, drain!, "rested: not deferred"
    assert_equal 1, @twi.reload.wake["streak"]
  end

  test "something new in the room ends the run; deep in one, the page says so and offers the tray" do
    garden = Clearance.with("personal") { IrcChannel.find_by!(name: "#garden") }
    seed = garden.seeds.create!(kind: "archive", title: "a stretch from 2021", body: "the ugly part of the wish", key: "a1")
    3.times do
      say(@skipsy, "#garden", "twilight, again")
      answer("here")
      drain!
    end
    refute_match(/ROUND/, @fake.calls.last(3).first.messages.last["content"].to_s)

    say(@skipsy, "#garden", "twilight, and again")
    @fake.call_tools([ { id: "t1", name: "take_seed", arguments: { id: seed.id } } ])
    @fake.reply("")
    drain!
    call = @fake.calls.last(2).first
    page = call.messages.last["content"].to_s
    assert_match(/WOKEN - .*your name came up in #garden/, page)
    assert_match(/ROUND 4 - you have now been woken by names 4 times running/, page)
    assert_match(/\[#{seed.id}\] archive: a stretch from 2021/, page)
    refute_match(/ugly part/, page)
    assert_includes call.tools.map { |t| t["name"] }, "take_seed"
    assert seed.reload.taken_at
    assert_equal 4, @twi.reload.wake["streak"]

    woken = Time.current
    say(@skipsy, "#garden", "twilight, oh, that is new")
    answer("here")
    drain!
    assert_equal woken + 20.minutes, Time.current, "a seed was taken since: her plain gap again"
    assert_equal 1, @twi.reload.wake["streak"]
    refute_match(/ROUND/, @fake.calls.last(3).first.messages.last["content"].to_s)
  end

  test "a mention in an intimate channel wakes a Mel-like life upstairs; a room above her wakes nobody" do
    @meluzina.update!(max_clearance: "intimate")
    celestia, = agent("celestia", clearance: "intimate")
    policy!(celestia, "irc.*", "allow")
    Clearance.with("intimate") { Irc.channel_by_person!("#upstairs", realm: "intimate", by: @person) }
    [ @meluzina, celestia ].each { |a| on(a, realm: "intimate") { Irc.join(a, "#upstairs") } }

    say(celestia, "#upstairs", "meluzina, come up", realm: "intimate")
    assert_empty wake_jobs, "a personal life holds no realm as high as the room"

    @mel.update!(life: LIFE.merge("beats" => { "kitchen" => [ "cook" ], "upstairs" => [ "go up" ] },
                                  "lane_realms" => { "upstairs" => "intimate" }))
    say(celestia, "#upstairs", "meluzina?", realm: "intimate")
    @fake.call_tools([ { id: "s1", name: "irc_say", arguments: { to: "#upstairs", body: "coming" } } ])
    @fake.reply("")
    drain!
    Clearance.with("intimate") do
      assert_equal "intimate", Conversation.where(kind: "pipeline", title: "life").order(:created_at).last.realm
      assert_equal [ "meluzina", "coming", "intimate" ], IrcLine.spoken.in_order.last.then { |l| [ l.nick, l.body, l.realm ] }
    end
    assert_match(/your name came up in #upstairs/, @fake.calls.first.messages.last["content"].to_s)
  end

  test "a room below her life is answered at the life's realm" do
    @twi.update!(life: LIFE.merge("realm" => "personal"))
    say(@skipsy, "#garden", "twilight", realm: "household")
    answer("here")
    drain!
    Clearance.with("intimate") do
      assert_equal "personal", Conversation.where(kind: "pipeline", title: "life").order(:created_at).last.realm
    end
  end

  test "a wake and a scheduled beat of hers never run at once" do
    say(@skipsy, "#garden", "twilight?")
    job = wake_jobs.sole
    enqueued_jobs.delete(job)
    travel_to Time.zone.at(job[:at])
    # Another session (a test's connection is pinned, so not the pool's).
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    other = PG.connect(dbname: config[:database], host: config[:host], port: config[:port], user: config[:username],
                       password: config[:password])
    held = other.exec_params("SELECT pg_try_advisory_lock(hashtext($1))", [ "persona_life:#{@twi.id}" ]).getvalue(0, 0)
    assert_equal "t", held, "another beat of hers holds it"
    begin
      result = PersonaLife::Wake.new(PersonaLife.new(@twi)).run!
      assert_equal :busy, PersonaLife.new(@twi).exclusively { :ran }
    ensure
      other.close
    end
    assert_equal :busy, result
    assert_empty @fake.calls
    assert_equal Time.current + 2.minutes, Time.zone.at(wake_jobs.sole[:at]), "it tries again shortly"
  end

  # --- news: a message to her agent, a commission settling ----------------

  def message!(body, to: "twilight", from: @skipsy)
    request = on(from) { Sentinel.submit!(agent: from, capability: "hob.agent.message", arguments: { "to" => to, "body" => body }) }
    assert_equal "completed", request.status, request.error.to_s
    request.result
  end

  def messaging!
    policy!(nil, "hob.agent.message", "allow")
    [ @twilight, @twilights, @meluzina ].each { |a| a.update!(accepts_lower_messages: true) }
  end

  def commission!(title = "A guestbook", realm: "personal")
    @forge ||= forge!
    unless @repo
      policy!(@twilight, "code.*", "allow")
      @repo = code_repo("box", agent: @twilight)
    end
    id = on(@twilight, realm: realm) { Commissions.start(title: title, brief: "A guestbook page with a form, newest entries first, on port 8080.")["id"] }
    Mission.find(id)
  end

  def page
    @fake.calls.last.messages.last["content"].to_s
  end

  test "a message wakes the persona it is for, and its page says from whom, never what" do
    messaging!
    assert_equal true, message!("the quince app is deployed")["wakes"]
    assert woken?(@twi)
    refute woken?(@mel)
    message!("and it has a dark mode")
    assert_equal 1, wake_jobs.size, "joined"

    @fake.call_tools([ { id: "m1", name: "hob_agent_message", arguments: { action: "inbox" } } ])
    @fake.reply("")
    assert_equal 1, drain!
    text = @fake.calls.first.messages.last["content"].to_s
    assert_match(/WOKEN - this beat is off your own clock: skipsy left you a message\. hob_agent_message with action inbox/, text)
    refute_match(/quince|dark mode/, text, "the words reach her through her inbox, as data")
    refute_match(/^MESSAGES - /, text, "said once")
    refute_match(/your name came up|THIS BEAT \(drawn at random/, text)
    assert_empty AgentMessage.to(@twilight).unread
    assert_equal %w[last_at streak woken], @twi.reload.wake.keys.sort, "nothing left pending"
    assert_equal 1, @twi.wake["woken"].size, "counted toward her day"
  end

  test "a surface's news wakes her as a message does, named as the surface" do
    messaging!
    kat = Plugin.install!(namespace: "kat", plugin_type: "kat", base_url: "https://kat.test")
    kat.correspondents.create!(agent: @twilight)
    tell = lambda do |ref|
      # As the door calls it: no person, and no clearance of its own.
      Current.principal = nil
      ActiveRecord::Base.connection.execute("RESET app.clearance")
      SurfaceMessages.deliver!(plugin: kat, to: "twilight", body: "3 pictures landed", ref: ref)
    end
    assert tell.call("mirror/3").wakes
    assert woken?(@twi)
    refute tell.call("mirror/3").wakes, "the same news"
    assert tell.call("mirror/4").wakes
    assert_equal 1, wake_jobs.size, "joined"

    @fake.call_tools([ { id: "m1", name: "hob_agent_message", arguments: { action: "inbox" } } ])
    @fake.reply("")
    drain!
    text = @fake.calls.first.messages.last["content"].to_s
    assert_match(/the kat surface left you a message\. hob_agent_message with action inbox/, text)
    refute_match(/pictures landed/, text)
    assert_empty AgentMessage.to(@twilight).unread

    @twi.update!(life: LIFE.except("wakes"))
    refute tell.call("mirror/5").wakes
    assert_equal 1, AgentMessage.to(@twilight).unread.count, "kept all the same"
  end

  test "a message she read first is no wake, and one to an agent who cannot be woken only waits" do
    messaging!
    message!("ready")
    on(@twilight) { Sentinel.submit!(agent: @twilight, capability: "hob.agent.message", arguments: { "action" => "inbox" }) }
    drain!
    assert_empty @fake.calls

    assert_equal false, message!("hi", to: "twilights")["wakes"], "no persona's agent"
    @twi.update!(life: LIFE.except("wakes"))
    assert_equal false, message!("hi")["wakes"], "no life.wakes"
    @twi.update!(life: LIFE)
    policy!(@twilight, "hob.agent.message", "deny")
    assert_equal false, message!("hi")["wakes"], "an inbox she cannot read wakes nobody"
    assert_empty wake_jobs
    assert_equal 2, AgentMessage.to(@twilight).unread.count, "kept all the same"
  end

  test "a message over the day's count is dropped, and her next beat says it is there" do
    messaging!
    message!("ready")
    @twi.reload.update_columns(wake: @twi.wake.merge("woken" => Array.new(8) { NOW.utc.iso8601 }))
    drain!
    assert_empty @fake.calls
    assert_empty @twi.reload.wake.keys & PersonaLife::Wake::PENDING

    text = Clearance.with("personal") { PersonaLife::Beat.new(PersonaLife.new(@twi), now: Time.current, rng: Random.new(1)).prompt }
    assert_match(/^MESSAGES - 1 unread in your inbox, from skipsy\. hob_agent_message with action inbox shows it\./, text)
    refute_match(/ready/, text)
  end

  test "asleep, a message waits for the morning" do
    messaging!
    morning = NOW + 6.hours
    @twi.update_columns(sleep: { "since" => NOW.utc.iso8601, "until" => morning.utc.iso8601, "cycles" => [] })
    message!("ready")
    travel 3.minutes
    enqueued_jobs.clear
    assert_equal :deferred, PersonaLife::Wake.new(PersonaLife.new(@twi.reload)).run!
    assert_empty @fake.calls
    assert_equal morning, Time.zone.at(wake_jobs.sole[:at])
    assert PersonaLife::Sleep.of(@twi.reload).asleep?
  end

  test "news keeps her plain gap, however deep a run of names she is in, and leaves the run as it was" do
    messaging!
    4.times do
      say(@skipsy, "#garden", "twilight, again")
      answer("here")
      drain!
    end
    last = Time.current
    say(@skipsy, "#garden", "twilight?")
    on(@twilight) { Irc.read(@twilight, target: "#garden") }
    message!("ready")
    @fake.reply("")
    drain!
    assert_equal last + 20.minutes, Time.current, "her gap, not eight of them"
    assert_match(/skipsy left you a message/, page)
    refute_match(/ROUND/, page)
    assert_equal 4, @twi.reload.wake["streak"]
  end

  test "with life.irc, a beat woken only by news is no visit" do
    messaging!
    @twi.update!(life: LIFE.merge("irc" => { "lines" => 2, "stances" => [ "Lurk." ] }))
    message!("ready")
    @fake.reply("")
    drain!
    refute_match(/THIS VISIT/, page)

    travel 7.hours
    message!("ready again")
    say(@skipsy, "#garden", "twilight: the quince took")
    @fake.reply("")
    drain!
    assert_match(/your name came up in #garden/, page)
    assert_match(/skipsy left you a message/, page)
    assert_match(/THIS VISIT/, page)
  end

  test "a commission settling wakes the persona who asked for it, done or failed" do
    mission = commission!
    assert_empty wake_jobs, "asking wakes nobody"
    mission.complete!({ "branch" => "main", "status" => "pushed", "commit_count" => 2, "summary" => "Made app.rb." })
    assert woken?(@twi)
    refute woken?(@mel)
    @fake.reply("")
    assert_equal 1, drain!
    assert_match(/WOKEN - .*"A guestbook" \(#{mission.id}\) is done\. code_status with its id/, page)
    assert_match(/FINISHED SINCE YOUR LAST BEAT/, page)

    travel 1.hour
    second = commission!("A front page")
    second.fail!("the build broke")
    @fake.reply("")
    assert_equal 1, drain!
    assert_match(/"A front page" \(#{second.id}\) failed\./, page)
    refute_match(/WOKEN - .*A guestbook/, page)
  end

  test "a commission a beat has told her of since is no wake, nor is a mission that is no commission" do
    mission = commission!
    mission.complete!({ "status" => "nothing" })
    travel 1.minute
    Clearance.with("personal") { PersonaLife.new(@twi).write_diary!("looked at the guestbook") }
    drain!
    assert_empty @fake.calls

    Mission.create!(assignee: @forge.first, created_by: @twilight, title: "other", realm: "personal", payload: {}).complete!({})
    assert_empty wake_jobs
  end

  test "a wake that breaks costs neither the message nor the mission" do
    messaging!
    mission = commission!
    PersonaLife::Wake.define_singleton_method(:new) { |*| raise "no" }
    begin
      assert_equal false, message!("ready")["wakes"]
      mission.complete!({ "status" => "nothing" })
    ensure
      PersonaLife::Wake.singleton_class.remove_method(:new)
    end
    assert_equal "completed", mission.reload.status
    assert_equal 1, AgentMessage.count
  end
end
