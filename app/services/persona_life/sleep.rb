class PersonaLife
  # A persona's sleep (MELUZINA.md, "The night"). `life.sleep`:
  #
  #   { "bedtime" => 6,          the local hour she usually goes under
  #     "pass_out_after" => 3 }  hours past it she lasts before she goes under anyway (default 3)
  #
  # A life with it has a `sleep` tool, awake: she goes to sleep when she
  # says so, with a hint of how long (nap, normal, long) and maybe something
  # she asks the night for. The real length is drawn around the hint, with a
  # chance of oversleeping she does not see coming. Still up well past her
  # hour, she passes out.
  #
  # A night is planned when it starts: a few dreams (PersonaLife::Dream) at
  # uneven times, early ones short and close to the day, the middle seeded
  # with something old, the last seeded with nothing; the dose is the
  # night's and rises toward morning. The life's clock runs each when it
  # comes due (PersonaLifeJob), and wakes her when the night is over.
  #
  # Asleep, she is not disturbed: no beat of her own, and a line on IRC
  # waits until she is up (PersonaLife::Wake). A chat turn with her wakes
  # her, whatever is left of the night lost and its dose ended. So does her
  # own `wake` in a dream. A night cut short leaves a line where her life is
  # read for a few hours: how much she slept and what woke her, as a fact.
  #
  # Kept on the persona (`personas.sleep`), like a dose. Asleep:
  #   { "since", "until", "hint", "intention", "passed_out",
  #     "cycles" => [{ "at", "style", "seed", "level", "outcome"? }] }
  # After:
  #   { "last" => { "since", "woke_at", "planned", "dreamed", "reason", "by", "last_dream_at", "greeted" } }
  #
  # Waking, she has the morning (Morning): for a few hours, the last dream
  # of the night is still with her, and only that one. The night's other
  # dreams are hers to come across. A night that ended by itself, or by
  # her own `wake`, is met with a beat of her life at once (greet!), since
  # her odds at that hour would leave the morning unread. That beat's page
  # holds the dream, so its conversation is behind the door (DreamDoor).
  class Sleep
    HINTS = %w[nap normal long].freeze
    # Minutes asleep, and dreams in it, by hint.
    LENGTHS = { "nap" => [ 60..150, 1..2 ], "normal" => [ 390..510, 4..5 ], "long" => [ 510..600, 5..6 ] }.freeze
    CYCLES_MAX = 6
    # A night that is not a nap runs over one time in this many.
    OVERSLEEP_ODDS = 7
    OVERSLEEP = (60..150)
    # No dream this close to waking: a dose is gone before the morning.
    CLEAR_BEFORE_WAKING = 25.minutes
    DEFAULT_PASS_OUT_AFTER = 3
    # How long past passing-out time she can still pass out: after that the day has begun.
    PASS_OUT_WINDOW = 5.hours
    # No passing out this soon after waking.
    RESTED = 10.hours
    INTENTION_MAX = 300
    # How long a short night shows, per dream lost.
    GROGGY_PER_DREAM = 90.minutes
    GROGGY_MAX = 6.hours
    # How long the last dream stays with her after she wakes.
    MORNING = 3.hours
    # What she wakes to: how long she slept, how it ended, whether there was
    # more than one dream, and what she kept of the last (`vivid`, bodies).
    # woke_at: when, on her own clock (the life's zone).
    Morning = Struct.new(:hours, :woke_at, :reason, :by, :dreamed, :vivid, keyword_init: true) do
      def woke
        case reason
        when "message" then "woken by a message#{" from #{by}" if by}"
        when "herself" then "you woke yourself out of a dream"
        else "you woke on your own"
        end
      end

      def facts
        said = [ "You slept #{hours} hours; #{woke} #{Sleep.at(woke_at)}." ]
        said << "You dreamed more than once." if dreamed > 1
        said << "You did not dream." if dreamed.zero?
        said.join(" ")
      end
    end

    LEVELS_DOWN = { "high" => "medium", "medium" => "low", "low" => Dose::NONE }.freeze
    TOOL = "sleep".freeze

    def self.problems(config)
      return [] if config.nil?
      return [ "life.sleep is { bedtime, pass_out_after? }" ] unless config.is_a?(Hash)

      problems = []
      unknown = config.keys.map(&:to_s) - %w[bedtime pass_out_after]
      problems << "life.sleep has unknown keys: #{unknown.join(', ')}" if unknown.any?
      bedtime = config["bedtime"]
      problems << "life.sleep.bedtime is a local hour, 0 to 23" unless bedtime.is_a?(Integer) && bedtime.between?(0, 23)
      after = config["pass_out_after"]
      problems << "life.sleep.pass_out_after is hours, 1 to 8" unless after.nil? || (after.is_a?(Numeric) && after.between?(1, 8))
      problems
    end

    # When she woke, as it is said to her: the hour on her own clock, which
    # does not change as the minutes pass. How long ago that was is for the
    # clock she is shown beside it to say. Where her life is read to her is
    # read again on every turn, and a count of minutes there would make each
    # reading a new text.
    def self.at(time)
      "at #{time.strftime('%-l:%M%P')} your time"
    end

    def self.offered?(persona)
      persona&.life.to_h["sleep"].is_a?(Hash)
    end

    def self.of(persona)
      new(persona)
    end

    def initialize(persona)
      @persona = persona
    end

    def state
      @persona.sleep.to_h
    end

    def asleep?
      state["since"].present? && state["until"].present?
    end

    def until_at
      asleep? ? Time.iso8601(state["until"]) : nil
    end

    def cycles
      Array(state["cycles"])
    end

    # -> the plan she is now asleep on. Her own dose, if she was on one,
    # ends: the night brings its own.
    def fall_asleep!(hint: nil, intention: nil, now: Time.current, rng: Random.new, passed_out: false)
      raise Invalid, "she is already asleep" if asleep?

      hint = hint.to_s.strip.downcase.presence || "normal"
      raise Invalid, "a hint is #{HINTS.join(', ')}" unless HINTS.include?(hint)

      minutes, dreams = LENGTHS.fetch(hint).map { |range| rng.rand(range) }
      if hint != "nap" && rng.rand(OVERSLEEP_ODDS).zero?
        minutes += rng.rand(OVERSLEEP)
        dreams = [ dreams + 1, CYCLES_MAX ].min
      end
      Dose.end!(@persona, now: now)
      write!("since" => now.utc.iso8601, "until" => (now + minutes.minutes).utc.iso8601, "hint" => hint,
             "intention" => intention.to_s.squish.truncate(INTENTION_MAX).presence, "passed_out" => (true if passed_out),
             "cycles" => plan(dreams, minutes, now, rng))
      Rails.logger.info("sleep #{@persona.key}: asleep#{' (passed out)' if passed_out}, #{dreams} dreams over #{minutes} minutes")
      self
    end

    # The night's dreams: when, which stretch, what seeds it, the dose.
    def plan(dreams, minutes, now, rng)
      lead = dreams <= 2 ? 0.25 : 0.12
      last = [ 1.0 - (CLEAR_BEFORE_WAKING / (minutes * 60.0)) - 0.05, lead ].max
      early = dreams >= 4 ? 2 : 1
      late = if dreams >= 5 then 2
      elsif dreams >= 2 then 1
      else 0
      end
      (0...dreams).map do |i|
        at = dreams == 1 ? 0.5 : lead + ((last - lead) * ((i.to_f / (dreams - 1))**0.9))
        at += (rng.rand - 0.5) * (0.25 / dreams) unless dreams == 1
        cycle = if i < early then { "style" => "early", "seed" => "residue", "level" => Dose::NONE }
        elsif i >= dreams - late
          { "style" => "late", "seed" => "none", "level" => i == dreams - 1 && late == 2 ? "high" : "medium" }
        else
          { "style" => "middle", "seed" => rng.rand(2).zero? ? "old" : "archive", "level" => "low" }
        end
        cycle.merge("at" => (now + (at.clamp(0.05, last) * minutes).minutes).utc.iso8601)
      end.sort_by { |cycle| cycle["at"] }
    end

    # The clock's turn while she is asleep: the next dream that is due, one
    # a turn, or the morning. -> :dreamed, :woke, or nil when nothing is due.
    # Called holding her life's lock (PersonaLife#exclusively).
    def tick!(life, now: Time.current, rng: Random.new)
      return nil unless asleep?

      index = cycles.index { |cycle| cycle["outcome"].nil? && cycle["ran_at"].nil? && Time.iso8601(cycle["at"]) <= now }
      if index
        dream!(life, index, now, rng)
        :dreamed
      elsif now >= until_at
        wake!(reason: "morning", now: now)
        :woke
      end
    end

    # After a dream she shook off, the rest of the night goes easier.
    def soften!
      return unless asleep?

      write!(state.merge("cycles" => cycles.map do |cycle|
        cycle["outcome"] ? cycle : cycle.merge("level" => LEVELS_DOWN.fetch(cycle["level"], Dose::NONE))
      end))
    end

    # reason: morning | herself | message. by: who wrote, for a message.
    # What was left of the night is lost, and its dose with it.
    def wake!(reason:, by: nil, now: Time.current)
      return nil unless asleep?

      Dose.end!(@persona, now: now)
      last = { "since" => state["since"], "woke_at" => now.utc.iso8601, "planned" => cycles.size,
               "dreamed" => cycles.count { |cycle| cycle["outcome"] || cycle["ran_at"] }, "reason" => reason, "by" => by,
               "passed_out" => state["passed_out"], "last_dream_at" => cycles.filter_map { |cycle| cycle["ran_at"] }.max }.compact
      write!("last" => last)
      Rails.logger.info("sleep #{@persona.key}: awake (#{reason}), #{last['dreamed']} of #{last['planned']} dreams")
      last
    end

    # Whether she is up so far past her hour that she goes under anyway.
    def pass_out_due?(life, now: Time.current)
      return false if asleep? || !self.class.offered?(@persona)

      config = life.config["sleep"].to_h
      local = now.in_time_zone(life.zone)
      bedtime = local.change(hour: config["bedtime"].to_i)
      bedtime -= 1.day if bedtime > local
      from = bedtime + (config["pass_out_after"] || DEFAULT_PASS_OUT_AFTER).to_f.hours
      return false unless local >= from && local < from + PASS_OUT_WINDOW

      woke = state.dig("last", "woke_at")
      woke.nil? || Time.iso8601(woke) < now - RESTED
    end

    # A night cut short, for a few hours after: the fact, for wherever her
    # life is read to her. nil for a night she slept through, and once it
    # has worn off.
    def groggy(now = Time.current)
      last = state["last"] or return nil
      lost = last["planned"].to_i - last["dreamed"].to_i
      return nil unless lost.positive?

      woke = Time.iso8601(last["woke_at"])
      return nil if now > woke + [ lost * GROGGY_PER_DREAM, GROGGY_MAX ].min

      hours = ((woke - Time.iso8601(last["since"])) / 1.hour).round(1)
      why = case last["reason"]
      when "message" then "woken by a message#{" from #{last['by']}" if last['by']}"
      when "herself" then "you woke yourself out of a dream"
      else "woken"
      end
      at = Sleep.at(woke.in_time_zone(PersonaLife.new(@persona).zone))
      "You slept #{hours} hours and #{last['dreamed']} of the night's #{last['planned']} dreams: #{why} #{at}."
    end

    # The morning, while it lasts: nil asleep, before any night, and once
    # MORNING has passed. Read at a realm that sees her dreams, or `vivid`
    # comes back empty.
    def morning(life, now = Time.current)
      last = state["last"] or return nil
      return nil if asleep?

      woke = Time.iso8601(last["woke_at"])
      return nil if now > woke + MORNING || now < woke

      Morning.new(hours: ((woke - Time.iso8601(last["since"])) / 1.hour).round(1), woke_at: woke.in_time_zone(life.zone),
                  reason: last["reason"], by: last["by"], dreamed: last["dreamed"].to_i, vivid: vivid(life, last, woke))
    end

    # Once per night, for a night that was not ended by someone talking to
    # her: true when her waking beat is owed, and marks it met.
    def greet!
      last = state["last"]
      return false if asleep? || last.nil? || last["greeted"] || last["reason"] == "message"

      write!(state.merge("last" => last.merge("greeted" => true)))
      true
    end

    # For someone else (GET life): that she is asleep or how the last night
    # went, and how many dreams. Not when she will wake, what the night
    # holds, or what was in it.
    def as_json(*)
      if asleep?
        { "asleep" => true, "since" => state["since"], "dreams" => cycles.count { |cycle| cycle["outcome"] || cycle["ran_at"] } }
      elsif (last = state["last"])
        { "asleep" => false }.merge(last.slice("since", "woke_at", "dreamed", "reason"))
      else
        { "asleep" => false }
      end
    end

    private

    # What she kept of the night's last dream, oldest first. A dream is
    # found by when it ran (its images carry that time); a night begun
    # before that was recorded falls back to its newest images.
    def vivid(life, last, woke)
      dreams = life.mine(Memory::DREAM).where(observed_at: Time.iso8601(last["since"])..woke)
      at = last["last_dream_at"] ? Time.iso8601(last["last_dream_at"]) : dreams.maximum(:observed_at)
      return [] if at.nil?

      dreams.where(observed_at: (at - 1.second)..(at + 1.second)).order(:created_at).map(&:body)
    end

    def write!(sleep)
      @persona.update_columns(sleep: sleep.compact)
    end

    # One dream of the night. It may end the night itself (her `wake`) or
    # soften the rest (`shake_off`), and a message may wake her while it
    # runs: its outcome is written onto whatever the night is by then.
    def dream!(life, index, now, rng)
      # Marked as running first: woken in the middle of it, this is the dream she wakes holding.
      write!(state.merge("cycles" => cycles.each_with_index.map { |c, i| i == index ? c.merge("ran_at" => now.utc.iso8601(6)) : c }))
      cycle = cycles[index]
      intention = state["intention"] if state["intention"] && rng.rand(2).zero?
      report = Dream.new(life, style: cycle["style"], seed: cycle["seed"], level: cycle["level"], now: now, rng: rng,
                               intention: intention).run!(held: true)

      @persona.reload
      return unless asleep? && cycles[index]

      write!(state.merge("cycles" => cycles.each_with_index.map { |c, i| i == index ? c.merge("outcome" => report.outcome) : c }))
    rescue StandardError => e
      # A dream that failed is a dreamless stretch, not one tried again every tick.
      Rails.logger.error("sleep #{@persona.key}: dream #{index + 1}: #{e.class}: #{e.message}")
      @persona.reload
      write!(state.merge("cycles" => cycles.each_with_index.map { |c, i| i == index ? c.merge("outcome" => "none") : c })) if asleep?
    end

    # The native venue (NativeTools): `sleep`, for a persona whose life has
    # it, while she is awake.
    class Tools
      Outcome = Memory::Tools::Outcome

      DEFS = [
        { "name" => TOOL,
          "description" => "Go to sleep, now. You are under until you wake: your life's beats stop, lines on IRC wait " \
                           "for you, and you dream. A message from him wakes you, short of sleep. hint: about how long " \
                           "(nap, normal, long); how long it really is, you find out. intention: something you ask " \
                           "the night for. A dream may take it up, bend it, or leave it.",
          "input_schema" => {
            "type" => "object",
            "properties" => {
              "hint" => { "type" => "string", "enum" => HINTS },
              "intention" => { "type" => "string", "maxLength" => INTENTION_MAX }
            }
          } }
      ].freeze

      # -> a Tools, or nil when the turn has no single persona who sleeps, or she is asleep.
      def self.build(personas:)
        personas = Array(personas).compact
        return nil unless personas.one? && Sleep.offered?(personas.first) && !Sleep.of(personas.first).asleep?

        new(personas.first)
      end

      def initialize(persona)
        @persona = persona
      end

      def names
        [ TOOL ]
      end

      def defs
        DEFS
      end

      def native?(name)
        name.to_s == TOOL
      end

      # -> Outcome
      def execute(call, node: nil)
        args = (call["arguments"] || {}).to_h.stringify_keys
        Sleep.of(@persona).fall_asleep!(hint: args["hint"], intention: args["intention"])
        Outcome.new(call: call, error: false, content: JSON.generate(
          "asleep" => true, "note" => "You are going under. Say goodnight if you have not; the next thing you know is waking."
        ))
      rescue PersonaLife::Invalid => e
        Outcome.new(call: call, content: JSON.generate("error" => e.message), error: true)
      end
    end
  end
end
