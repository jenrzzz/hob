class PersonaLife
  # What a day of hers leans to (MELUZINA.md, "The day"). Lanes drawn evenly
  # gave her a life with many rooms and no days: eighteen lanes at under two
  # lane beats a day put her somewhere unrelated every beat, and brought any
  # one of them round every ten days (2026-12-29). `life.bent`:
  #
  #   { "lanes" => ["workshop", "book"],  the lanes a day may lean to (default every lane)
  #     "share" => 0.6 }                  of her lane beats, how many go to the day's bent
  #
  # A life with it has a `bent` tool on beats of her own: she names one or
  # two lanes the day is for, with a few words of why, or none. It is kept
  # as an observation she authors at the life's realm (kind `bent`,
  # `source.lanes`) and lasts until she next sleeps. While it holds, `share`
  # of her lane beats go back to a lane of it, though the lane was just
  # used, and the page says she is picking it up, not starting over. With
  # none, the day goes wherever it is drawn, as every day did before.
  class Bent
    KIND = "bent".freeze
    TOOL = "bent".freeze
    OPTIONS = %w[lanes share].freeze
    LANES_MAX = 2
    NOTE_MAX = 200
    DEFAULT_SHARE = 0.6
    # How long one holds in a life that does not sleep, and the longest in one that does.
    LASTS = 20.hours
    LONGEST = 30.hours

    # Checks `life.bent`. -> problems, empty when it reads.
    def self.problems(config, beats:)
      return [] if config.nil?
      return [ "life.bent is a map: { lanes?, share? }" ] unless config.is_a?(Hash)

      config = config.stringify_keys
      problems = []
      unknown = config.keys - OPTIONS
      problems << "life.bent has unknown keys: #{unknown.join(', ')}" if unknown.any?
      known = beats.is_a?(Hash) ? beats.keys.map(&:to_s) : []
      problems << "life.bent needs life.beats: a day leans to a lane" if known.empty?
      lanes = config["lanes"]
      if !lanes.nil? && !(lanes.is_a?(Array) && lanes.any? && lanes.all? { |lane| lane.is_a?(String) })
        problems << "life.bent.lanes is a list of lanes"
      elsif lanes && (lanes - known).any?
        problems << "life.bent.lanes names #{(lanes - known).join(', ')}, not among its beats"
      end
      share = config["share"]
      problems << "life.bent.share is a chance, above 0 and up to 1" unless share.nil? || (share.is_a?(Numeric) && share.positive? && share <= 1)
      problems
    end

    def initialize(life)
      @life = life
      @config = life.config["bent"].is_a?(Hash) ? life.config["bent"].stringify_keys : nil
    end

    def offered?
      lanes.any?
    end

    # The lanes a day of hers may lean to.
    def lanes
      return [] if @config.nil?

      known = @life.config["beats"].to_h.keys.map(&:to_s)
      @config["lanes"] ? Array(@config["lanes"]).map(&:to_s) & known : known
    end

    def share
      (@config.to_h["share"] || DEFAULT_SHARE).to_f
    end

    # Today's, or nil: the one she set since she last woke.
    def current(now = Time.current)
      return nil unless offered?

      latest = kept.order(observed_at: :desc).first or return nil
      return nil if latest.observed_at > now || latest.observed_at < now - LONGEST
      return latest if since(now).nil? ? latest.observed_at > now - LASTS : latest.observed_at >= since(now)

      nil
    end

    # The lanes today leans to; empty on a day with no bent.
    def leaning(now = Time.current)
      Array(current(now)&.source.to_h["lanes"]) & lanes
    end

    # lanes: at most LANES_MAX of `lanes`; none is a day that goes wherever
    # it is drawn. -> the observation.
    def set!(lanes:, note: nil, at: Time.current)
      raise Invalid, "her days have no bent" unless offered?

      picked = Array(lanes).map { |lane| lane.to_s.strip }.reject(&:blank?).uniq
      raise Invalid, "a day leans to #{LANES_MAX} lanes at most" if picked.size > LANES_MAX
      raise Invalid, "a day can lean to: #{self.lanes.join(', ')}" if (picked - self.lanes).any?

      said = note.to_s.squish.truncate(NOTE_MAX).presence
      kept.each { |old| Memory.retire!(old, reason: "a new bent", realm: @life.realm) }
      Memory.remember!(about: @life.entity, author: @life.entity, kind: KIND, realm: @life.realm, observed_at: at,
                       body: said || (picked.any? ? picked.join(", ") : "wherever it goes"),
                       source: { "lanes" => picked, "note" => said }.compact, embed: false)
    end

    # The lane this beat goes back to, or nil for an ordinary draw. Not the
    # lane she was just in when the day has another. Draws nothing from the
    # dice on a day with no bent.
    def drawn(rng, now = Time.current, last: nil)
      leaning = self.leaning(now)
      return nil if leaning.empty?
      return nil unless rng.rand < share

      pool = leaning - [ last.to_s ]
      (pool.empty? ? leaning : pool).sample(random: rng)
    end

    # Its words and lanes, for the diary's repeat-guard: what a day is for
    # is meant to come back.
    def words(now = Time.current)
      today = current(now) or return []

      [ today.source.to_h["note"], *leaning(now) ].compact
    end

    def as_json(now = Time.current)
      today = current(now) or return nil

      { "id" => today.id, "lanes" => leaning(now), "note" => today.source.to_h["note"],
        "set_at" => today.observed_at.utc.iso8601 }.compact
    end

    private

    def kept
      @life.mine(KIND).where(realm: @life.realm)
    end

    # When her day began: when she last woke, in a life that sleeps.
    def since(now)
      return @since if defined?(@since)

      woke = Sleep.offered?(@life.persona) && @life.sleep.state.dig("last", "woke_at")
      @since = woke ? Time.iso8601(woke) : nil
    end
  end
end
