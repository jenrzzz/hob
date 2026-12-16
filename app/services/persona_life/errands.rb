class PersonaLife
  # Things she said she'd go and do (MELUZINA.md, "Errands"). In a
  # conversation she says she's off to write a note or finish a room. Said in
  # words alone, nothing carried it into her life, and beats drawn at random
  # never went there: she promised him one note three days running
  # (2026-12-16). `later` keeps it, as an observation she authors at the
  # life's realm (kind `errand`, `source.status` open). Her next beat on her
  # own clock is that errand, ahead of the paper or a lane, and the beat's
  # `errand` tool closes it: done, with where it went, or let go.
  #
  # One that two beats brought her and neither closed, or that sat past
  # LAPSE, goes quietly. Nothing in her life holds it against her.
  #
  #   source: { "status" => "open" | "done", "said_at", "tries",
  #             "where"?, "closed_at"? }
  class Errands
    KIND = "errand".freeze
    LANE = "errand".freeze
    TOOL = "later".freeze
    WHAT_MAX = 300
    WHERE_MAX = 300
    OPEN_MAX = 3
    # Beats that may bring her one errand before it lapses.
    TRIES = 2
    LAPSE = 4.days
    # How long a finished errand is mentioned in her conversations.
    DONE_SHOWN = 36.hours
    # An errand waiting at least SETTLE lifts the chance of a beat to ODDS.
    SETTLE = 1.hour
    ODDS = 0.15

    def initialize(life)
      @life = life
    end

    # Oldest first.
    def open
      kept.where("observations.source->>'status' = 'open'").order(:observed_at).to_a
    end

    # Finished within DONE_SHOWN, oldest first.
    def done(now = Time.current)
      kept.where("observations.source->>'status' = 'done'").where("observations.observed_at > ?", now - DONE_SHOWN)
          .order(:observed_at).to_a
    end

    # One waiting long enough that a beat should come sooner.
    def waiting?(now = Time.current)
      open.any? { |o| o.observed_at <= now - SETTLE }
    end

    # -> the errand's observation. Saying the same thing again keeps the one
    # already open.
    def promise!(what, at: Time.current)
      text = what.to_s.squish.truncate(WHAT_MAX)
      raise Invalid, "say what it is" if text.blank?

      current = open
      same = current.find { |o| o.body.casecmp?(text) }
      return same if same
      raise Invalid, "#{OPEN_MAX} things are already waiting for you; do one or let one go first" if current.size >= OPEN_MAX

      Memory.remember!(about: @life.entity, author: @life.entity, kind: KIND, body: text, realm: @life.realm,
                       observed_at: at, source: { "status" => "open", "said_at" => at.utc.iso8601, "tries" => 0 })
    end

    # The errand a beat at `now` goes to: the oldest still open, once the
    # lapsed have gone.
    def due(now = Time.current)
      lapse!(now)
      open.first
    end

    # A beat is bringing her this one.
    def sent!(errand)
      errand.update_columns(source: errand.source.merge("tries" => errand.source["tries"].to_i + 1))
    end

    # outcome: done (where: where it went) or let_go.
    def close!(errand, outcome:, where: nil, at: Time.current)
      raise Invalid, "that errand is already closed" unless errand.current? && errand.source["status"] == "open"

      case outcome.to_s
      when "done"
        errand.update_columns(observed_at: at, source: errand.source.merge(
          "status" => "done", "closed_at" => at.utc.iso8601, "where" => where.to_s.squish.truncate(WHERE_MAX).presence
        ).compact)
      when "let_go"
        Memory.retire!(errand, reason: "she let it go", realm: @life.realm)
      else
        raise Invalid, "outcome is done or let_go"
      end
      errand
    end

    # For the persona stage of a conversation (PersonaLife#render).
    def render_lines(now = Time.current)
      lines = []
      if (waiting = open).any?
        lines << "- Things you said you'd go and do (a beat of your own brings each one to you; none needs doing here):"
        waiting.each { |o| lines << "  - #{o.body}" }
      end
      if (finished = done(now)).any?
        lines << "- Done, since you said you would:"
        finished.each { |o| lines << "  - #{o.body}#{" (#{o.source['where']})" if o.source['where'].present?}" }
      end
      lines
    end

    def as_json(now = Time.current)
      (open + done(now)).map do |o|
        { "id" => o.id, "what" => o.body, "status" => o.source["status"], "said_at" => o.source["said_at"],
          "where" => o.source["where"], "closed_at" => o.source["closed_at"] }.compact
      end
    end

    private

    def kept
      @life.mine(KIND).where(realm: @life.realm)
    end

    def lapse!(now)
      open.each do |o|
        next unless o.source["tries"].to_i >= TRIES || o.observed_at < now - LAPSE

        Memory.retire!(o, reason: "lapsed", realm: @life.realm)
      end
    end

    # `later`, in a conversation with her (ChatTurn brings it to NativeTools):
    # what she says she'll go and do, kept for her life. Not in a beat or the
    # fold: a beat does things, and the fold answers in a shape.
    class Tools
      Outcome = Memory::Tools::Outcome

      DEFS = [
        { "name" => TOOL,
          "description" => "Keep something you've said you'll go and do on your own time: a note to write, a room " \
                           "to finish, a thing to look into. A few words of what it is. Your life brings it back: " \
                           "your next beat goes there, and you do it then, for real. Use it whenever you tell him " \
                           "you're off to do something, rather than only saying so. It needs nothing doing now.",
          "input_schema" => { "type" => "object", "required" => %w[what],
                              "properties" => { "what" => { "type" => "string", "maxLength" => WHAT_MAX } } } }
      ].freeze

      # -> a Tools, or nil when the turn has no single persona with a life.
      def self.build(personas:)
        personas = Array(personas).compact
        return nil unless personas.one? && personas.first.life.is_a?(Hash) && personas.first.life["instruction"].present?

        new(PersonaLife.new(personas.first))
      end

      def initialize(life)
        @life = life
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
        @life.errands.promise!(args["what"])
        Outcome.new(call: call, error: false, content: JSON.generate(
          "kept" => true, "note" => "Kept. A beat of your own brings it to you soon; nothing more to do about it here."
        ))
      rescue PersonaLife::Invalid, Gateway::Invalid => e
        Outcome.new(call: call, content: JSON.generate("error" => e.message), error: true)
      end
    end
  end
end
