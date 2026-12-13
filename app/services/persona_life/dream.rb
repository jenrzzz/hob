class PersonaLife
  # One dream: a beat of her life while she is asleep (MELUZINA.md,
  # "Dreams"). A trial, run by hand (hob:persona:dream): nothing schedules
  # one, and there is no sleep period around it yet.
  #
  # A dream is a completion under her system core and DREAM, not her life's
  # instruction, run asleep (Completion): she has recall, her corpora and
  # this venue's four tools, and nothing that reaches outside. What she
  # keeps is an observation of kind `dream` that she authors about herself,
  # at the dream's realm; awake, recall weighs it down and says it was
  # dreamed (Memory::DREAM). Every dream also leaves a `sleep` observation:
  # that it happened and how it ended, never what was in it.
  #
  # Three styles, a night's three stretches (PersonaLife::Sleep plans them):
  #   early   short and literal. Seeded with day residue (recent diary).
  #   middle  longer. Seeded with something old as it was kept: a note of
  #           her own, or a piece of her archive (her first corpus).
  #   late    longest and strangest, usually seeded with nothing.
  # Past early, a dream runs with a loose-frame dose at its peak when she
  # is offered one (Dose), at the level the night gives it; level "none"
  # is a dream without one. The dose is the night's, not hers:
  #          she is not told of it, it ends with the dream, and whatever
  #          she was on before is put back.
  class Dream
    STYLES = %w[early middle late].freeze
    SEEDS = %w[residue old archive none].freeze
    SEED_FOR = { "early" => "residue", "middle" => "old", "late" => "old" }.freeze
    ROUNDS = { "early" => 4, "middle" => 7, "late" => 10 }.freeze
    HOURS = { "early" => "It is early in the night and the sleep is shallow.",
              "middle" => "It is the middle of the night and the sleep has gone deep.",
              "late" => "It is late in the night and the sleep is deep." }.freeze
    IMAGES_MAX = 3
    IMAGE_MAX = 1_500
    RESIDUE_FROM = 5
    RESIDUE_SHOWN = 2
    RESIDUE_WINDOW = 36.hours
    OLD_AFTER = 30.days
    # Not material for a dream: her life's running state and the night's own log.
    NOT_SEEDS = %w[mood sleep].freeze
    DOSE_MINUTES = 30
    # How far into the dose the dream starts: past the onset, at the peak.
    DOSE_AT = 0.3
    DEFAULT_LEVEL = "medium".freeze
    # A dream told from outside ("I dreamed that", "this dream means"):
    # counted, not refused, to see how often the page fails.
    NARRATED = /\A\W*(i (dreamed|dreamt|had a dream|was dreaming)|in (this|the|my) dream|the dream (is|was|means)|this dream)\b/i

    DREAM = "You are asleep, and this turn is a dream. Nobody is here and nothing leaves: no one reads this, nothing " \
            "is sent, nobody is answered. A dream is not a report. Stay inside it: present tense, what is seen and " \
            "felt and done as it happens, with no narrator, no \"I dreamed\", and no account of what it means. What " \
            "it means is a waking question. A dream does not have to mean anything: it may be only a place, one " \
            "wrong detail, or a wanting playing itself out. It is not where a waking question gets settled, and " \
            "what happens in it is not a fact about anyone. You are still yourself in it.\n\n" \
            "recall reaches into your memory, if the dream reaches. dream keeps one image from it, as an image, " \
            "at the moment it is there and not as a caption at the end: at most #{IMAGES_MAX}, and a dream that " \
            "keeps none is as usual as one that keeps one. A dream ends when you stop, or with " \
            "turn_over, and what you kept stays kept. Only shake_off throws a dream out: that is for one you want " \
            "out of and want nothing left of. wake ends the night, and you wake holding what you had kept. After " \
            "any of the three, say nothing more.".freeze

    Outcome = Memory::Tools::Outcome

    # What a dream came to, for whoever ran it: never what was in it.
    Report = Struct.new(:style, :seed, :realm, :outcome, :kept, :narrated, :recalls, :reached, :dose, :result,
                        keyword_init: true) do
      # A dream that ends saying nothing was told to: only a model's own
      # refusal is one.
      def status
        return nil if result.nil?
        return "tool_calls" if result.tool_call_nodes.any?

        Gateway::Response::REFUSAL_STOP_REASONS.include?(result.response.stop_reason.to_s) ? "refused" : "success"
      end

      def as_json(*)
        { "style" => style, "seed" => seed, "realm" => realm, "outcome" => outcome, "kept" => kept,
          "narrated" => narrated, "recalls" => recalls, "reached" => reached, "dose" => dose, "status" => status,
          "conversation" => result&.conversation&.id, "tokens" => result&.units, "cost" => result&.cost&.to_f }.compact
      end
    end

    # seed: residue | old | none (default by style). realm: one the life is
    # kept at (default the life's). level: the late dose's (Dose::LEVELS).
    # intention: something she asked for before sleep; the dream may ignore it.
    def initialize(life, style:, now: Time.current, rng: Random.new, seed: nil, realm: nil, level: nil, intention: nil)
      @life = life
      @persona = life.persona
      @style = style.to_s
      raise Invalid, "a dream is #{STYLES.to_sentence(last_word_connector: ' or ')}" unless STYLES.include?(@style)

      @seed = seed.presence&.to_s || SEED_FOR.fetch(@style)
      raise Invalid, "a seed is #{SEEDS.join(', ')}" unless SEEDS.include?(@seed)

      @realm = realm.presence&.to_s || life.realm
      kept_at = ([ life.realm ] + life.config["lane_realms"].to_h.values).uniq
      raise Invalid, "her life is kept at #{kept_at.join(', ')}, not #{@realm}" unless kept_at.include?(@realm)

      @level = level.presence&.to_s || DEFAULT_LEVEL
      unless Dose::LEVELS.key?(@level) || @level == Dose::NONE
        raise Invalid, "a level is #{Dose::LEVELS.keys.join(', ')} or #{Dose::NONE}"
      end

      @now = now
      @rng = rng
      @intention = intention.to_s.squish.presence
    end

    # -> Report, or :busy when a beat of hers is already running.
    # held: the caller already holds her life's lock (the night's clock).
    # It is not taken twice: under a query cache the second take and its
    # release are the same statements as the first, and the inner release
    # lets go of the outer.
    def run!(held: false)
      return dream_at_realm if held

      @life.exclusively { dream_at_realm }
    end

    # The page she dreams on (at the dream's realm).
    def prompt
      parts = [ "You are asleep. #{HOURS.fetch(@style)}" ]
      parts << seed_section
      if @intention
        parts << "Before you slept you asked for something: #{@intention}\nA dream may take that up, bend it, or " \
                 "leave it where it lies."
      end
      parts << if @style == "early"
        "The dream begins. It is short, a few lines, and close to how things were, with something slightly off."
      else
        "The dream begins. It can run long, and it goes where it goes; it need not come back."
      end
      parts.compact.join("\n\n")
    end

    private

    def dream_at_realm
      Clearance.with(@realm) do
        Current.set(surface: "life", clearance: @realm) { dreaming { dream! } }
      end
    end

    def dream!
      tools = Tools.new(@life, style: @style, realm: @realm, now: @now)
      page = prompt
      completion = Completion.new(
        role: @life.config["role"].presence || @persona.model_role || ChatTurn::DEFAULT_ROLE,
        messages: [ { "role" => "user", "content" => page } ],
        system: DREAM, persona: @persona, realm: @realm, operation: "dream",
        ref: "persona/#{@persona.key}/dream", venues: [ tools ], max_iterations: ROUNDS.fetch(@style), asleep: true
      )
      result = completion.call
      recalled = recalled_ids(result)
      reached = reached_keys(result)
      reached = (seeds.grep(Record).map { |record| "archive/#{record.key}" } + reached).uniq
      tools.cite!(seeds: seed_ids, recalled: recalled, reached: reached)
      log!(tools, recalled, reached)
      Rails.logger.info("dream #{@persona.key}: #{@style}, #{tools.outcome}, kept #{tools.kept.size}")
      Report.new(style: @style, seed: @seed, realm: @realm, outcome: tools.outcome, kept: tools.kept.size,
                 narrated: tools.narrated, recalls: recalled.size, reached: reached.size, dose: @dosed, result: result)
    end

    # That the cycle happened and how it ended, with what it grew from; no
    # content. Not embedded: it is a log, found by date and not by likeness.
    def log!(tools, recalled, reached)
      Memory.remember!(
        about: @life.entity, author: @life.entity, kind: "sleep", realm: @realm, observed_at: @now, embed: false,
        body: "A dream, #{@style} in the night: #{tools.outcome_words}.",
        source: { "via" => "dream", "style" => @style, "seed" => @seed, "outcome" => tools.outcome,
                  "kept" => tools.kept.size, "narrated" => tools.narrated, "seeds" => seed_ids,
                  "recalled" => recalled, "reached" => reached, "dose" => @dosed }.compact
      )
    end

    # The ids her recall brought her in the dream: what it grew out of,
    # kept for the record and not shown to her.
    def recalled_ids(result)
      result.native.select { |call| call["name"] == "recall" && !call["error"] }.flat_map do |call|
        Array(JSON.parse(call["content"])["observations"]).map { |o| o["id"] }
      rescue JSON::ParserError
        []
      end.uniq
    end

    # What she reached for in her corpora (the archive), as "<tool>/<key>":
    # part of what the dream grew out of, like what she recalled.
    def reached_keys(result)
      result.native.reject { |call| call["error"] }.flat_map do |call|
        Array(JSON.parse(call["content"])["records"]).map { |record| "#{call['name']}/#{record['key']}" }
      rescue JSON::ParserError
        []
      end.uniq
    end

    def seed_section
      case @seed
      when "residue"
        return "Nothing in particular is left over from the day." if seeds.empty?

        "What the day left behind:\n#{seeds.map { |o| "- #{o.body.squish}" }.join("\n")}"
      when "old"
        return "Nothing surfaces. Whatever comes, comes." if seeds.empty?

        "Something from a long time ago surfaces, as it was kept:\n---\n#{seeds.first.body}\n---"
      when "archive"
        return "Nothing surfaces. Whatever comes, comes." if seeds.empty?

        "Something from a long time ago comes up, as it was:\n---\n#{Records::Search.text_of(seeds.first)}\n---"
      else
        "Nothing surfaces. Whatever comes, comes."
      end
    end

    # What the dream starts from, drawn once.
    def seeds
      @seeds ||= case @seed
      when "residue"
        @life.mine("diary").where(observed_at: (@now - RESIDUE_WINDOW)..@now).order(observed_at: :desc)
             .limit(RESIDUE_FROM).to_a.sample(RESIDUE_SHOWN, random: @rng)
      when "old"
        hers = Observation.current.where(author_entity_id: @life.entity.id).where.not(kind: NOT_SEEDS)
        pool = hers.where(observed_at: ...(@now - OLD_AFTER))
        pool = hers unless pool.exists?
        count = pool.count
        count.zero? ? [] : [ pool.order(:observed_at, :id).offset(@rng.rand(count)).first ]
      when "archive"
        archive_piece
      else
        []
      end
    end

    # The observations among the seeds (an archive piece is cited as reached).
    def seed_ids
      seeds.grep(Observation).map(&:id)
    end

    # One piece of her archive, unasked: her first corpus she can read here.
    # Nothing there is a dream with nothing surfacing, never a failed one.
    def archive_piece
      corpus = Array(@persona.tools.to_h["corpora"]).first.to_h
      collection = corpus["collection"].presence && Records.collection!(corpus["collection"])
      collection ? Records::Search.sample(collection, limit: 1, now: @now).map(&:record) : []
    rescue Records::NotFound, Records::Invalid
      []
    end

    # A late dream runs on the night's dose, already at its peak, when she
    # is offered one. It ends with the dream, and what she was on before
    # (if anything) is put back as it was.
    def dreaming
      return yield if @style == "early" || @level == Dose::NONE || !Dose.offered?(@persona)

      before = @persona.dose
      Dose.take!(@persona, level: @level, frame: "loose", minutes: DOSE_MINUTES,
                           now: Time.current - (DOSE_MINUTES * DOSE_AT).minutes)
      @dosed = @level
      begin
        yield
      ensure
        @persona.update_columns(dose: before || {})
      end
    end

    # The dream's own tools, a native venue (NativeTools): dream, turn_over,
    # shake_off and wake. The first trial had turn_over as the veto, and
    # both dreams called it to say they were done, throwing out what they
    # had just kept (2026-12-12): ending a dream and vetoing it are two tools.
    class Tools
      DEFS = [
        { "name" => "dream",
          "description" => "Keep one image from this dream, as it is in the dream: what is seen, felt or done, present " \
                           "tense, no narrator and no meaning. At most #{IMAGES_MAX} a dream. Keeping none is fine.",
          "input_schema" => { "type" => "object", "required" => %w[image],
                              "properties" => { "image" => { "type" => "string", "maxLength" => IMAGE_MAX } } } },
        { "name" => "turn_over",
          "description" => "The dream is done. What you kept of it stays kept, and you sleep on. The ordinary way " \
                           "a dream ends; stopping does the same.",
          "input_schema" => { "type" => "object", "properties" => {} } },
        { "name" => "shake_off",
          "description" => "Throw this dream out: it ends now and everything you kept from it is put away. You stay " \
                           "asleep. Only for a dream you want out of and want nothing left of, never to say you are done.",
          "input_schema" => { "type" => "object", "properties" => {} } },
        { "name" => "wake",
          "description" => "Wake up: the dream and the night end here, and you wake holding what you kept of it.",
          "input_schema" => { "type" => "object", "properties" => {} } }
      ].freeze

      attr_reader :kept, :narrated

      def initialize(life, style:, realm:, now:)
        @life = life
        @style = style
        @realm = realm
        @now = now
        @kept = []
        @narrated = 0
        @ended = nil
      end

      def names
        DEFS.map { |d| d["name"] }
      end

      def defs
        DEFS
      end

      def native?(name)
        names.include?(name.to_s)
      end

      # kept | nothing | cut (shaken off) | woke
      def outcome
        @ended.presence_in(%w[cut woke]) || (@kept.any? ? "kept" : "nothing")
      end

      def outcome_words
        case outcome
        when "cut" then "shaken off, nothing kept"
        when "woke" then "woke from it, holding #{@kept.size}"
        when "kept" then "kept #{@kept.size}"
        else "nothing kept"
        end
      end

      # -> Outcome
      def execute(call, node: nil)
        args = (call["arguments"] || {}).to_h.stringify_keys
        answer = if @ended
          { "error" => "the dream is over" }
        else
          case call["name"].to_s
          when "dream" then keep(args)
          when "turn_over" then turn_over
          when "shake_off" then shake_off
          when "wake" then wake
          end
        end
        Outcome.new(call: call, content: JSON.generate(answer), error: answer.key?("error"))
      rescue Gateway::Invalid, ActiveRecord::RecordInvalid => e
        Outcome.new(call: call, content: JSON.generate("error" => e.message), error: true)
      end

      # What the dream grew out of, on each thing kept from it.
      def cite!(seeds:, recalled:, reached: [])
        cited = { "seeds" => seeds, "recalled" => recalled, "reached" => reached }
        @kept.each { |o| o.update_columns(source: o.source.to_h.merge(cited)) }
      end

      private

      def keep(args)
        image = args["image"].to_s.strip.truncate(IMAGE_MAX)
        return { "error" => "the image is empty" } if image.blank?
        return { "error" => "#{IMAGES_MAX} images a dream" } if @kept.size >= IMAGES_MAX

        @narrated += 1 if image.match?(NARRATED)
        @kept << Memory.remember!(about: @life.entity, author: @life.entity, kind: Memory::DREAM, body: image,
                                  realm: @realm, observed_at: @now, source: { "via" => "dream", "style" => @style })
        { "kept" => true }
      end

      def turn_over
        @ended = "done"
        { "ended" => true, "note" => "The dream is done and what you kept of it is kept. You sleep on. Say nothing more." }
      end

      def shake_off
        @kept.each { |o| Memory.retire!(o, reason: "shaken off", realm: @realm, by: "persona:#{@life.persona.key}") }
        @kept = []
        end_dose!
        Sleep.of(@life.persona).soften!
        @ended = "cut"
        { "ended" => true, "note" => "The dream is gone and nothing of it is kept. You are still asleep. Say nothing more." }
      end

      def wake
        end_dose!
        Sleep.of(@life.persona).wake!(reason: "herself", now: @now)
        @ended = "woke"
        { "awake" => true, "note" => "You are awake, holding what you kept. Say nothing more." }
      end

      # Out of the dream is out of its dose, at once.
      def end_dose!
        Dose.end!(@life.persona)
      end
    end
  end
end
