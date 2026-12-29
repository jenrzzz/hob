# A persona's life between conversations (MELUZINA.md, "A persona's life").
# `personas.life`:
#
#   { "instruction" => "...",            how her life turns are written (required)
#     "realm" => "personal",             where her life is kept (default personal)
#     "zone" => "America/Chicago",       whose hours the odds are in (default UTC)
#     "odds" => { "0-5" => 0.2, ... },   chance per 15-minute check, by local hour (default 0.1)
#     "min_gap_minutes" => 180,          never two beats closer than this
#     "role" => "...",                   model role (default the persona's)
#     "max_iterations" => 24,            tool rounds a beat may take (default ToolExchange's); a life
#                                        with a machine to tinker on wants more than a diary needs
#     "beats" => { lane => [direction, ...] },   where a beat may go, drawn avoiding recent lanes
#     "lane_realms" => { lane => realm },  a lane kept at a realm above the life's (see below)
#     "paper" => { "url" => <JSON Feed>, "odds" => 3, "skip" => 1 },  read on one beat in `odds`,
#                                        past the first `skip` items (a briefing)
#     "dial" => "off" | "rare" | "daily" | "open", whether a whisper may go out: never, after a
#                                                  cooldown, or whenever she has one (hers to judge)
#     "home" => <conversation id>,       where whispers land; set at the box (hob:persona:home)
#     "wakes" => { "gap_minutes" => 20, "per_day" => 8, "delay_minutes" => 3 },  a beat soon after
#                                        her agent is named or written to on IRC, is sent a
#                                        message, or has a commission settle (PersonaLife::Wake)
#     "budget" => { "tokens_per_day" => 200_000 },  what her life may spend in a day before her
#                                        wakes and her IRC lines stop (PersonaLife::Budget)
#     "irc" => { "lines" => 3, "sheet" => "..." },  how she is on IRC: a woken beat is a visit, a
#                                        stance and a few lines (PersonaLife::Visit)
#     "sleep" => { "bedtime" => 6, "pass_out_after" => 3 },  she sleeps, and dreams (PersonaLife::Sleep)
#     "window" => { "console" => "jenner-jetkvm", "odds" => 4, "realm" => "intimate" },  a look at his
#                                        desk on one beat in `odds` (PersonaLife::Window)
#     "bent" => { "lanes" => [lane, ...], "share" => 0.6 },  a day may lean to a lane or two she
#                                        names, and goes back to them (PersonaLife::Bent)
#     "routines" => { "max" => 4 } }     she keeps routines of her own making (PersonaLife::Routines)
#
# Every life has errands (PersonaLife::Errands): what she said in a
# conversation she'd go and do, kept with `later`, and brought to her by
# her next beat of her own.
#
# Her life is observations she authors about herself, at the life's realm:
# `diary` (one per beat), `mood` (superseded each beat), `chew` (the one
# thing she sits with: superseded as it moves, retired when put down). A
# whisper is an assistant node appended to her home conversation with
# meta.whisper, which a bridge following that conversation delivers.
#
# A lane in `lane_realms` is kept at a realm of its own, at or above the
# life's: a beat drawn to it runs there (its completion, its tools, her
# agent's), and its diary entry and mood are written there. It reads her
# life across realms; nothing it writes reaches a reader below it. It
# never supersedes or retires an observation of a lower realm: its mood is
# a new one beside the life's, and the newest visible is her mood. It has
# no chew and no whisper (the whisper lands in her home conversation).
#
# Nothing here names a persona; the instruction and the beats are hers,
# pushed with the rest of her.
class PersonaLife
  class Invalid < StandardError; end

  OPTIONS = %w[instruction realm zone odds min_gap_minutes role max_iterations note unworn fold beats lane_realms paper
               dial home rooms wakes budget irc company sleep window bent routines].freeze
  # What a push from a surface never replaces: where her whispers land, and
  # the rooms a surface opened for her.
  KEPT = %w[home rooms].freeze
  ROOMS_MAX = 60
  MAX_ITERATIONS = 60
  UNWORN_MAX = 40
  DIALS = %w[off rare daily open].freeze
  COOLDOWNS = { "rare" => 60.hours, "daily" => 18.hours }.freeze
  DEFAULT_ODDS = 0.1
  DEFAULT_GAP = 180

  DIARY_MAX = 500
  DIARY_SHOWN = 3
  DIARY_SHOWN_CHARS = 220
  WHISPER_MAX = 200
  OBSESSION_MAX = 80
  OBSESSION_BEATS_MAX = 8
  CHEW_SUBJECT_MAX = 120
  CHEW_NOTE_MAX = 400
  CHEW_TAKE_MAX = 1800
  CHEW_NOTES_MAX = 8
  CHEW_STALE = 4.days
  CHEW_EXPIRE = 8.days
  CHEW_SOURCES = %w[paper house conversation archive].freeze
  AVOID_RECENT_LANES = 4
  PRESENCE_WINDOW = 12.hours
  # A user line this recent means a turn may be under way in the home
  # conversation; a whisper appended now could land off the branch.
  TALKING_WINDOW = 2.minutes

  # Checks a persona's `life` config. -> problems, empty when it reads.
  def self.problems(config)
    config = config.to_h.stringify_keys
    return [] if config.empty?

    problems = []
    unknown = config.keys - OPTIONS
    problems << "life has unknown keys: #{unknown.join(', ')}" if unknown.any?
    problems << "life.instruction is required" if config["instruction"].blank?
    begin
      Realm.rank_of(config["realm"]) if config["realm"].present?
    rescue ArgumentError, KeyError
      problems << "life.realm #{config['realm']} is not a realm"
    end
    if config["zone"].present? && ActiveSupport::TimeZone[config["zone"].to_s].nil?
      problems << "life.zone #{config['zone']} is not a time zone"
    end
    problems << "life.dial is off, rare or daily" if config["dial"].present? && !DIALS.include?(config["dial"])
    problems << "life.odds maps hour ranges (\"0-5\") to chances" unless odds_read?(config["odds"])
    problems << "life.beats maps lanes to lists of directions" unless beats_read?(config["beats"])
    problems.concat(lane_realm_problems(config))
    rounds = config["max_iterations"]
    unless rounds.nil? || (rounds.is_a?(Integer) && rounds.between?(2, MAX_ITERATIONS))
      problems << "life.max_iterations is a whole number from 2 to #{MAX_ITERATIONS}"
    end
    note = config["note"]
    unless note.nil? || (note.is_a?(String) && note.strip.present? && note.length <= Shells::MAX_PATH && !note.match?(/[\0\r\n]/))
      problems << "life.note is the path of a file on her machine"
    end
    unworn = config["unworn"]
    unless unworn.nil? || (unworn.is_a?(Array) && unworn.size <= UNWORN_MAX && unworn.all? { |w| w.is_a?(String) && w.match?(/\A[[:alpha:]' -]{1,40}\z/) })
      problems << "life.unworn is a list of at most #{UNWORN_MAX} words that never wear out"
    end
    rooms = config["rooms"]
    unless rooms.nil? || (rooms.is_a?(Array) && rooms.size <= ROOMS_MAX && rooms.all? { |id| id.is_a?(String) && id.present? })
      problems << "life.rooms is a list of at most #{ROOMS_MAX} conversation ids"
    end
    problems.concat(Fold.problems(config["fold"]))
    problems.concat(Wake.problems(config["wakes"]))
    problems.concat(Budget.problems(config["budget"]))
    problems.concat(Visit.problems(config["irc"]))
    problems.concat(Irc::Company.problems(config["company"]))
    problems.concat(Sleep.problems(config["sleep"]))
    problems.concat(Window.problems(config["window"], life_realm: config["realm"].presence || "personal", beats: config["beats"]))
    problems.concat(Bent.problems(config["bent"], beats: config["beats"]))
    problems.concat(Routines.problems(config["routines"], beats: config["beats"]))
    paper = config["paper"]
    problems << "life.paper needs a url" if paper.present? && (!paper.is_a?(Hash) || paper["url"].blank?)
    problems
  end

  def self.odds_read?(odds)
    return true if odds.nil?
    return false unless odds.is_a?(Hash)

    odds.all? { |range, chance| range.to_s.match?(/\A\d{1,2}(-\d{1,2})?\z/) && chance.is_a?(Numeric) && chance.between?(0, 1) }
  end

  def self.beats_read?(beats)
    return true if beats.nil?

    beats.is_a?(Hash) && beats.all? { |lane, dirs| lane.present? && dirs.is_a?(Array) && dirs.all? { |d| d.is_a?(String) && d.present? } }
  end

  # Each lane named is one of the life's beats, and its realm is a realm no
  # lower than the life's.
  def self.lane_realm_problems(config)
    lanes = config["lane_realms"]
    return [] if lanes.nil?
    return [ "life.lane_realms maps lanes to realms" ] unless lanes.is_a?(Hash)

    beats = config["beats"].is_a?(Hash) ? config["beats"].keys.map(&:to_s) : []
    floor = rank_or_nil(config["realm"].presence || "personal")
    lanes.flat_map do |lane, slug|
      next [ "life.lane_realms names #{lane}, which is not one of its beats" ] unless beats.include?(lane.to_s)

      rank = rank_or_nil(slug.to_s)
      next [ "life.lane_realms.#{lane} #{slug} is not a realm" ] if rank.nil?
      next [ "life.lane_realms.#{lane} is below the life's realm" ] if floor && rank < floor

      []
    end
  end

  def self.rank_or_nil(slug)
    Realm.rank_of(slug)
  rescue ArgumentError
    nil
  end

  def self.living
    Persona.where("life ? 'instruction'")
  end

  attr_reader :persona, :config

  def initialize(persona)
    @persona = persona
    @config = persona.life.to_h.stringify_keys
  end

  def realm
    config["realm"].presence || "personal"
  end

  # Where a beat drawn to this lane runs and writes: its lane_realms entry,
  # else the life's realm.
  def realm_for(lane)
    return window.realm if lane.to_s == Window::LANE && window.configured?

    config["lane_realms"].to_h[lane.to_s].presence || realm
  end

  # The highest realm the life is kept at: where a reader sees all of it
  # (the scheduler's gap, the draw that avoids recent lanes).
  def top_realm
    ([ realm, (window.realm if window.configured?) ].compact + config["lane_realms"].to_h.values).max_by { |r| Realm.rank_of(r) }
  end

  # Where a beat woken from a room at `room` runs (PersonaLife::Wake): the
  # lowest realm the life is kept at that is no lower than the room, so a
  # room below the life is answered at the life's realm. Nil when the room
  # is above every realm the life holds: such a room wakes nobody.
  def realm_for_room(room)
    rank = Realm.rank_of(room)
    ([ realm ] + config["lane_realms"].to_h.values).uniq.select { |r| Realm.rank_of(r) >= rank }
                                                  .min_by { |r| Realm.rank_of(r) }
  end

  def elevated?(at)
    Realm.rank_of(at) > Realm.rank_of(realm)
  end

  # Whether the room her life is kept to has company (Irc::Company); a
  # life kept to none always has. Asked at her highest realm, so a line in
  # a lower room still finds the room she lives for.
  def company?(now = Time.current)
    kept = config["company"] or return true

    Clearance.with(top_realm) do
      room = IrcChannel.find_by(name: kept["room"])
      room.present? && Irc::Company.new(room).within?(Irc::Company.minutes(kept), now)
    end
  end

  def zone
    ActiveSupport::TimeZone[config["zone"].presence || "UTC"]
  end

  def dial
    DIALS.include?(config["dial"]) ? config["dial"] : "off"
  end

  # Tool rounds one beat may take.
  def max_iterations
    config["max_iterations"].presence&.to_i || ToolExchange::DEFAULT_MAX_ITERATIONS
  end

  # Words her diary's repeat-guard never wears out (Rut): names, mostly.
  def unworn
    Array(config["unworn"])
  end

  # A file on her machine she keeps for herself (where a build stands, what
  # is next), whose top a beat reads back to her; nil when she keeps none.
  def note
    config["note"].presence
  end

  # The agent this persona acts as (AgentTools), or nil.
  def agent
    return @agent if defined?(@agent)

    name = persona.tools.to_h.stringify_keys["agent"].presence
    @agent = name && Principal.find_by(name: name, kind: "agent")
  end

  # Her home conversation is usually above her life's realm (the Discord DM
  # runs at intimate). Her life may see that it exists, when he last wrote
  # and when she last whispered, and may append a whisper to it; it reads
  # the home's words only when the home is at or below the life's realm
  # (home_readable?), since what a beat reads lands in its own conversation.
  def home
    return @home if defined?(@home)

    @home = config["home"].presence && at_home { Conversation.find_by(id: config["home"]) }
  end

  # Her rooms (MELUZINA.md, "Rooms"): conversations of their own beside her
  # home, each a place she and someone go back to (a world they play in). A
  # surface opens one (POST life/rooms); the fold keeps each as it keeps her
  # home, by itself. Read as her home is, above her life's realm.
  def rooms
    ids = Array(config["rooms"])
    return [] if ids.empty?

    at_home { Conversation.chats.where(id: ids).index_by(&:id).values_at(*ids).compact }
  end

  # conversation: one the caller can read. -> her rooms' ids, after.
  def open_room!(conversation)
    ids = Array(config["rooms"])
    raise Invalid, "#{conversation.id} is her home" if conversation.id == config["home"]
    raise Invalid, "a room is a chat conversation" unless conversation.kind == "chat"
    raise Invalid, "she has #{ROOMS_MAX} rooms already; close one" if ids.size >= ROOMS_MAX && ids.exclude?(conversation.id)

    keep_rooms!(ids | [ conversation.id ])
  end

  # The conversation and what she kept of it stay; it is only no longer folded.
  def close_room!(id)
    keep_rooms!(Array(config["rooms"]) - [ id.to_s ])
  end

  def home_readable?(at = realm)
    home.present? && Realm.rank_of(home.realm) <= Realm.rank_of(at)
  end

  def at_home(&)
    Clearance.with(Realm.order(rank: :desc).first.slug, &)
  end

  def entity
    @entity ||= persona.memory_entity
  end

  # --- reading her life (at the caller's clearance) -----------------------

  # Hers, at every realm at or below the one being read at (RLS hides the
  # rest anyway): a reader at the life's realm sees what it always did, and
  # one above it also sees what her elevated lanes wrote.
  def mine(kind)
    Observation.current.where(entity_id: entity.id, author_entity_id: entity.id, kind: kind)
               .where("(SELECT rank FROM realms WHERE realms.slug = observations.realm) <= COALESCE(app_clearance_rank(), ?)",
                      Realm.rank_of(realm))
  end

  # Newest first.
  def diary(limit = DIARY_SHOWN)
    mine("diary").order(observed_at: :desc).limit(limit).to_a
  end

  def mood
    mine("mood").order(observed_at: :desc).first
  end

  def chew
    mine("chew").order(observed_at: :desc).first
  end

  def last_beat_at
    mine("diary").maximum(:observed_at)
  end

  # How many beats in a row the mood has carried this obsession.
  def obsession_beats(current = mood)
    handle = current&.source&.dig("obsession")
    return 0 if handle.blank?

    beats = 1
    prev = current
    while (prev = prev.supersedes_id && Observation.find_by(id: prev.supersedes_id)) && prev.source&.dig("obsession") == handle
      beats += 1
      break if beats > OBSESSION_BEATS_MAX
    end
    beats
  end

  def obsession_spent?(current = mood)
    obsession_beats(current) >= OBSESSION_BEATS_MAX
  end

  def recent_lanes
    mine("diary").order(observed_at: :desc).limit(AVOID_RECENT_LANES).filter_map { |o| o.source&.dig("lane") }
  end

  # One beat at a time for a persona, whichever clock started it (the
  # scheduler's or a wake): a session advisory lock on her id. -> the
  # block's value, or :busy when another beat of hers holds it.
  def exclusively
    connection = ActiveRecord::Base.connection
    key = connection.quote("persona_life:#{persona.id}")
    # Never from the query cache: a cached "true" is a lock not taken.
    return :busy unless connection.uncached { connection.select_value("SELECT pg_try_advisory_lock(hashtext(#{key}))") }

    begin
      yield
    ensure
      connection.uncached { connection.select_value("SELECT pg_advisory_unlock(hashtext(#{key}))") }
    end
  end

  def budget
    @budget ||= Budget.new(self)
  end

  # Her sleep (PersonaLife::Sleep): whether she is under, and how the last night went.
  def sleep
    Sleep.of(persona)
  end

  # Her look at his desk (PersonaLife::Window).
  def window
    @window ||= Window.new(self)
  end

  # What she said she'd go and do (PersonaLife::Errands).
  def errands
    Errands.new(self)
  end

  # What today leans to (PersonaLife::Bent).
  def bent
    @bent ||= Bent.new(self)
  end

  # The routines she keeps (PersonaLife::Routines).
  def routines
    @routines ||= Routines.new(self)
  end

  # Her life as she carries it, for kat or a bridge to show (GET life).
  def as_json(*)
    now = Time.current
    current_mood = mood
    current_chew = chew
    {
      "realm" => realm, "dial" => dial, "home" => config["home"], "budget" => budget.as_json(now),
      "last_beat_at" => last_beat_at&.utc&.iso8601, "last_whisper_at" => last_whisper&.created_at&.utc&.iso8601,
      "diary" => diary(60).reverse.map do |o|
        { "id" => o.id, "entry" => o.body, "at" => o.observed_at.utc.iso8601, "lane" => o.source&.dig("lane"),
          "wake" => o.source&.dig("wake") }.compact
      end,
      "mood" => current_mood && {
        "id" => current_mood.id, "disposition" => current_mood.body, "at" => current_mood.observed_at.utc.iso8601,
        "obsession" => (obsession_spent?(current_mood) ? nil : current_mood.source&.dig("obsession")),
        "obsession_beats" => obsession_beats(current_mood)
      }.compact,
      "chew" => current_chew && chew_json(current_chew, now),
      "errands" => errands.as_json(now).presence,
      "bent" => bent.as_json(now),
      "routines" => routines.as_json(now).presence,
      "rooms" => rooms_json.presence,
      "sleep" => (sleep.as_json if Sleep.offered?(persona))
    }.compact
  end

  def chew_json(observation, now = Time.current)
    source = observation.source.to_h
    { "id" => observation.id, "subject" => source["subject"], "from" => source["from"], "take" => observation.body,
      "notes" => Array(source["notes"]), "picked_up_at" => source["picked_up_at"],
      "moved_at" => observation.observed_at.utc.iso8601,
      "stale" => observation.observed_at < now - CHEW_STALE, "worn_out" => Array(source["notes"]).size >= CHEW_NOTES_MAX }.compact
  end

  # Her rooms as a surface lists them: only those the caller may read.
  def rooms_json
    ids = Array(config["rooms"])
    return [] if ids.empty?

    Conversation.chats.where(id: ids).index_by(&:id).values_at(*ids).compact.map do |room|
      last = room.message_nodes.where(role: %w[user assistant], kind: "text").maximum(:created_at)
      stand = Observation.current.where(author_entity_id: entity.id, kind: Fold::STAND).where("source->>'room' = ?", room.id)
                         .order(observed_at: :desc).first
      { "conversation" => room.id, "title" => room.title, "realm" => room.realm, "last_line_at" => last&.utc&.iso8601,
        "where_things_stand" => stand&.body }.compact
    end
  end

  def keep_rooms!(ids)
    persona.update!(life: persona.life.to_h.merge("rooms" => ids))
    @config = persona.life.to_h.stringify_keys
    ids
  end

  # Her day, for the persona stage of a conversation turn: what she has
  # been doing, her mood, and what she is chewing on. Second person, like
  # her system core.
  def render
    parts = []
    groggy = sleep.groggy
    parts << "- Sleep: #{groggy}" if groggy
    # In a conversation the morning is the facts and a pointer: what she
    # reads here lands in this conversation, so the dream comes by her hand.
    if (morning = sleep.morning(self))
      line = "- This morning: #{morning.facts}"
      line += " The last dream of the night is still with you: recall with kind dream brings it back, if you want to look." if morning.vivid.any?
      parts << line
    end
    current_mood = mood
    parts << "- Mood: #{current_mood.body}" if current_mood
    handle = current_mood&.source&.dig("obsession")
    parts << "- Current obsession: #{handle}" if handle.present? && !obsession_spent?(current_mood)
    entries = diary(DIARY_SHOWN).reverse
    if entries.any?
      parts << "- Lately (your diary, oldest first):"
      entries.each { |o| parts << "  - #{o.body.to_s.truncate(DIARY_SHOWN_CHARS)}" }
    end
    if (current = chew)
      source = current.source.to_h
      parts << "- What you've been chewing on: #{source['subject']}"
      parts << "  The take as it stands:\n#{current.body.to_s.lines.map { |l| "    #{l}" }.join}" if current.body.present?
    end
    parts.concat(errands.render_lines)
    parts.concat(day_lines)
    return nil if parts.empty?

    "## Your own life lately\n\n(Your life between conversations, kept by hob.)\n\n#{parts.join("\n")}"
  end

  # Her day as she set it, for a conversation: what today leans to, and the
  # routines she keeps. Facts about her own life; neither is made or changed here.
  def day_lines(now = Time.current)
    lines = []
    if (today = bent.current(now)) && (leaning = bent.leaning(now)).any?
      note = today.source.to_h["note"]
      lines << "- What today is for, by your own say: #{leaning.to_sentence}#{" (#{note})" if note}"
    end
    if (kept = routines.all).any?
      lines << "- Routines you keep (you made them; a beat of your own brings each):"
      kept.each { |o| lines << "  - #{o.body}, #{routines.when_words(o)}" }
    end
    lines
  end

  # --- writing her life ----------------------------------------------------

  # Every write takes the realm it is kept at (an elevated lane's, or the
  # life's), and supersedes or retires only what is kept at that same realm.

  def write_diary!(entry, lane: nil, at: Time.current, realm: self.realm, wake: false)
    Memory.remember!(about: entity, author: entity, kind: "diary", body: entry.to_s.strip.truncate(DIARY_MAX),
                     realm: realm, observed_at: at, source: { "lane" => lane, "wake" => (true if wake) }.compact)
  end

  def set_mood!(disposition:, obsession: nil, at: Time.current, realm: self.realm)
    raise Invalid, "a mood needs a disposition" if disposition.blank?

    source = { "obsession" => obsession.to_s.strip.truncate(OBSESSION_MAX).presence }.compact
    current = mine("mood").where(realm: realm).order(observed_at: :desc).first
    if current
      replacement = Memory.supersede!(current, body: disposition.to_s.strip, realm: realm, reason: "a new beat")
      replacement.update_columns(source: source, observed_at: at)
      replacement
    else
      Memory.remember!(about: entity, author: entity, kind: "mood", body: disposition.to_s.strip, realm: realm,
                       observed_at: at, source: source)
    end
  end

  # action: pick_up (puts any current one down), chew (it moved), spit_out.
  def chew!(action:, subject: nil, from: nil, note: nil, take: nil, at: Time.current, realm: self.realm)
    current = mine("chew").where(realm: realm).order(observed_at: :desc).first
    case action.to_s
    when "pick_up"
      raise Invalid, "pick_up needs a subject" if subject.blank?

      Memory.retire!(current, reason: "picked up something else", realm: realm) if current
      notes = note.present? ? [ { "note" => note.to_s.strip.truncate(CHEW_NOTE_MAX), "at" => at.utc.iso8601 } ] : []
      body = take.present? ? take.to_s.strip.truncate(CHEW_TAKE_MAX) : subject.to_s.strip
      Memory.remember!(about: entity, author: entity, kind: "chew", body: body,
                       realm: realm, observed_at: at,
                       source: { "subject" => subject.to_s.strip.truncate(CHEW_SUBJECT_MAX),
                                 "from" => (CHEW_SOURCES.include?(from.to_s) ? from.to_s : nil),
                                 "notes" => notes, "picked_up_at" => at.utc.iso8601 }.compact)
    when "chew"
      raise Invalid, "she isn't chewing on anything" if current.nil?

      source = current.source.to_h
      notes = Array(source["notes"])
      notes += [ { "note" => note.to_s.strip.truncate(CHEW_NOTE_MAX), "at" => at.utc.iso8601 } ] if note.present?
      body = take.present? ? take.to_s.strip.truncate(CHEW_TAKE_MAX) : current.body
      replacement = Memory.supersede!(current, body: body, realm: realm, reason: "it moved")
      replacement.update_columns(source: source.merge("notes" => notes.last(CHEW_NOTES_MAX)), observed_at: at)
      replacement
    when "spit_out"
      raise Invalid, "she isn't chewing on anything" if current.nil?

      Memory.retire!(current, reason: "put down", realm: realm)
    else
      raise Invalid, "action is pick_up, chew or spit_out"
    end
  end

  # A chew nobody touched for CHEW_EXPIRE is already gone.
  def expire_chew!(now = Time.current)
    current = mine("chew").where(realm: realm).order(observed_at: :desc).first
    Memory.retire!(current, reason: "went cold", realm: realm) if current && current.observed_at < now - CHEW_EXPIRE
  end

  # --- whispers ------------------------------------------------------------

  def last_whisper
    return nil unless home

    at_home { home.message_nodes.where("meta @> ?", { whisper: true }.to_json).order(created_at: :desc).first }
  end

  def last_seen_at
    return nil unless home

    at_home { home.message_nodes.where(role: "user").maximum(:created_at) }
  end

  # How many whispers she has sent since he last wrote in her home: what a
  # beat tells her in place of a limit.
  def whispers_unanswered
    return 0 unless home

    seen = last_seen_at
    at_home do
      sent = home.message_nodes.where("meta @> ?", { whisper: true }.to_json)
      (seen ? sent.where("created_at > ?", seen) : sent).count
    end
  end

  # Why a whisper can't go out now, or nil when it may.
  def whisper_blocked(now = Time.current)
    return "whispers are switched off for now" if dial == "off"
    return "she has no home conversation to whisper into" if home.nil?

    seen = last_seen_at
    return "he is talking with her right now" if seen && seen > now - TALKING_WINDOW

    # Open: no meter. Whether to send one is hers to judge, from what the
    # beat tells her (whispers_unanswered), not a cooldown's.
    cooldown = COOLDOWNS[dial] or return nil
    last = last_whisper
    return nil if last.nil? || last.created_at <= now - cooldown
    return nil if seen && seen > last.created_at

    "she whispered recently and he hasn't been by since"
  end

  # -> the whisper's node. Raises Invalid with the reason it can't go.
  def whisper!(body, now: Time.current)
    text = body.to_s.strip.truncate(WHISPER_MAX)
    raise Invalid, "a whisper needs words" if text.blank?
    if (reason = whisper_blocked(now))
      raise Invalid, reason
    end

    conversation = home
    at_home do
      branch = conversation.branch
      branch.with_lock do
        node = MessageNode.append!(conversation: conversation, parent_hash: branch.head_hash, role: "assistant",
                                   content: text, meta: { "whisper" => true, "persona" => persona.key })
        branch.advance!(node)
        conversation.touch
        node
      end
    end
  end

  # --- the beat ------------------------------------------------------------

  # Whether a beat is due now: past the gap, and the hour's odds come up.
  # Read at top_realm, or a beat an elevated lane wrote is not seen and the
  # gap is not kept.
  # A wake counts too: no scheduled beat within the wakes' gap of the last
  # one, whether or not that wake wrote in the diary.
  def due?(now: Time.current, rng: Random)
    return false if sleep.asleep?
    return false unless company?(now)

    last = last_beat_at
    gap = (config["min_gap_minutes"] || DEFAULT_GAP).to_i.minutes
    return false if last && last > now - gap

    wakes = Wake.new(self)
    return false if wakes.last_woken_at && wakes.last_woken_at > now - wakes.gap

    chance = chance_at(now.in_time_zone(zone).hour)
    # Something she said she'd go and do shouldn't wait on a quiet hour.
    chance = [ chance, Errands::ODDS ].max if errands.waiting?(now)
    # Nor should a routine she set for a quiet hour.
    chance = [ chance, Routines::ODDS ].max if routines.due?(now)
    rng.rand < chance
  end

  def chance_at(hour)
    odds = config["odds"].to_h
    hit = odds.find do |range, _|
      from, to = range.to_s.split("-").map(&:to_i)
      (from..(to || from)).cover?(hour)
    end
    hit ? hit.last.to_f : DEFAULT_ODDS
  end

  # Run one beat: a completion under her persona and the life instruction,
  # with her life's tools, her agent's, and her corpora. The lane is drawn
  # seeing every realm the life uses, so recent lanes are avoided wherever
  # they were kept; the beat then runs at its lane's realm.
  # -> Completion::Result
  #
  # A woken beat (PersonaLife::Wake) passes `wake`: { realm:, calls: [{ where, nick }] }.
  # It draws no lane and runs at the realm the wake chose.
  def beat!(now: Time.current, rng: Random.new, wake: nil)
    Clearance.with(realm) do
      Current.set(surface: "life", clearance: realm) { expire_chew!(now) }
    end
    beat = Beat.new(self, now: now, rng: rng, wake: wake)
    at = Clearance.with(top_realm) { beat.realm }
    Clearance.with(at) do
      Current.set(surface: "life", clearance: at) { beat.run! }
    end
  end
end
