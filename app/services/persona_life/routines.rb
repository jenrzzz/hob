class PersonaLife
  # Routines she keeps (MELUZINA.md, "The day"): things her day has in it
  # every day, made and unmade by her. `life.routines`:
  #
  #   { "max" => 4 }   how many she may keep at once (default 4)
  #
  # A life with it has a `routine` tool on beats of her own. A routine is a
  # few words of what it is and when: an hour range on her own clock, or
  # `waking`, the first beat after her morning. It may name one of her
  # lanes (or the paper), and then the beat goes there as that lane's beats
  # do. Kept as observations she authors at the life's realm (kind
  # `routine`):
  #
  #   source: { "when" => "hours" | "waking", "from"?, "to"?, "lane"?, "last_at"? }
  #
  # Once a day each: a beat of her own that lands in a routine's hours, when
  # it has not been met since they began, is that routine, after the
  # morning and any errand. One due lifts the chance of a beat to ODDS, so
  # a routine set for a quiet hour still mostly happens. Asleep through its
  # hours, it is missed, and nothing holds that against her.
  class Routines
    KIND = "routine".freeze
    TOOL = "routine".freeze
    LANE = "routine".freeze
    PAPER = "paper".freeze
    WAKING = "waking".freeze
    HOURS = "hours".freeze
    OPTIONS = %w[max].freeze
    DEFAULT_MAX = 4
    MAX = 1..8
    WHAT_MAX = 200
    # The chance of a beat, each check, while one is due.
    ODDS = 0.25
    # How long after waking a `waking` routine is still for today.
    AFTER_WAKING = 6.hours

    # Checks `life.routines`. -> problems, empty when it reads.
    def self.problems(config, beats: nil)
      return [] if config.nil?
      return [ "life.routines is a map: { max? }" ] unless config.is_a?(Hash)

      config = config.stringify_keys
      problems = []
      unknown = config.keys - OPTIONS
      problems << "life.routines has unknown keys: #{unknown.join(', ')}" if unknown.any?
      max = config["max"]
      problems << "life.routines.max is a whole number from #{MAX.min} to #{MAX.max}" unless max.nil? || (max.is_a?(Integer) && MAX.cover?(max))
      problems << "life.beats has a lane named #{LANE}, which life.routines uses" if beats.is_a?(Hash) && beats.key?(LANE)
      problems
    end

    def initialize(life)
      @life = life
      @config = life.config["routines"].is_a?(Hash) ? life.config["routines"].stringify_keys : nil
    end

    def offered?
      !@config.nil?
    end

    def max
      (@config.to_h["max"] || DEFAULT_MAX).to_i
    end

    # Where a routine may send her: her lanes, and the paper when she has one.
    def lanes
      paper = @life.config["paper"]
      @life.config["beats"].to_h.keys.map(&:to_s) + (paper.is_a?(Hash) && paper["url"].present? ? [ PAPER ] : [])
    end

    # Whether `waking` means anything in this life.
    def wakes?
      Sleep.offered?(@life.persona)
    end

    # Oldest first.
    def all
      return [] unless offered?

      kept.order(:created_at).to_a
    end

    # Makes one, or with `id` changes one of hers. -> the observation.
    def set!(what:, at_waking: false, from: nil, to: nil, lane: nil, id: nil, at: Time.current)
      raise Invalid, "her life keeps no routines" unless offered?

      text = what.to_s.squish.truncate(WHAT_MAX)
      raise Invalid, "say what it is" if text.blank?

      current = all
      old = id.present? ? current.find { |o| o.id.to_s == id.to_s } : current.find { |o| o.body.casecmp?(text) }
      raise Invalid, "no routine #{id} of yours" if id.present? && old.nil?
      raise Invalid, "you keep #{max} routines already; drop one first" if old.nil? && current.size >= max

      source = if at_waking
        raise Invalid, "waking is not a time in this life; give hours" unless wakes?

        { "when" => WAKING }
      else
        { "when" => HOURS, "from" => hour!(from, "from"), "to" => hour!(to.nil? ? from : to, "to") }
      end
      if lane.present?
        raise Invalid, "a routine can go to: #{lanes.join(', ')}" unless lanes.include?(lane.to_s)

        source["lane"] = lane.to_s
      end
      Memory.retire!(old, reason: "she changed it", realm: @life.realm) if old
      Memory.remember!(about: @life.entity, author: @life.entity, kind: KIND, body: text, realm: @life.realm,
                       observed_at: at, source: source, embed: false)
    end

    def drop!(id)
      old = all.find { |o| o.id.to_s == id.to_s } or raise Invalid, "no routine #{id} of yours"

      Memory.retire!(old, reason: "she dropped it", realm: @life.realm)
    end

    # The routine a beat at `now` is: the one due that has waited longest.
    def due(now = Time.current)
      all.select { |o| due_now?(o, now) }.min_by { |o| o.source["last_at"].to_s }
    end

    def due?(now = Time.current)
      due(now).present?
    end

    # A beat is this routine.
    def met!(routine, now = Time.current)
      routine.update_columns(source: routine.source.merge("last_at" => now.utc.iso8601))
    end

    # Whether it was met in today's turn of its hours.
    def met_today?(routine, now = Time.current)
      last = last_at(routine) or return false
      start = began(routine, now)
      start.present? && last >= start
    end

    # "between 1 and 3am", "when you wake".
    def when_words(routine)
      source = routine.source.to_h
      return "when you wake" if source["when"] == WAKING

      from, to = source["from"].to_i, source["to"].to_i
      from == to ? "around #{clock(from)}" : "between #{clock(from)} and #{clock((to + 1) % 24)}"
    end

    def line(routine, now = Time.current)
      lane = routine.source.to_h["lane"]
      "[#{routine.id}] #{routine.body} - #{when_words(routine)}#{" (#{lane})" if lane}" \
        "#{'; met today' if met_today?(routine, now)}"
    end

    def as_json(now = Time.current)
      all.map do |o|
        o.source.to_h.slice("when", "from", "to", "lane", "last_at").merge("id" => o.id, "what" => o.body, "words" => when_words(o))
      end
    end

    private

    def kept
      @life.mine(KIND).where(realm: @life.realm)
    end

    def hour!(value, name)
      hour = Integer(value.to_s, exception: false)
      raise Invalid, "#{name} is an hour on your own clock, 0 to 23" unless hour && hour.between?(0, 23)

      hour
    end

    def clock(hour)
      return "midnight" if hour.zero?
      return "noon" if hour == 12

      hour < 12 ? "#{hour}am" : "#{hour - 12}pm"
    end

    def last_at(routine)
      at = routine.source.to_h["last_at"]
      at && Time.iso8601(at)
    end

    # When today's turn of its hours began, or nil outside them.
    def began(routine, now)
      source = routine.source.to_h
      if source["when"] == WAKING
        woke = woke_at
        return nil if woke.nil? || now < woke || now > woke + AFTER_WAKING

        return woke
      end

      local = now.in_time_zone(@life.zone)
      from, to = source["from"].to_i, source["to"].to_i
      inside = from <= to ? (from..to).cover?(local.hour) : (local.hour >= from || local.hour <= to)
      return nil unless inside

      start = local.change(hour: from)
      start > local ? start - 1.day : start
    end

    def due_now?(routine, now)
      start = began(routine, now) or return false
      last = last_at(routine)
      last.nil? || last < start
    end

    def woke_at
      return nil unless wakes? && !@life.sleep.asleep?

      woke = @life.sleep.state.dig("last", "woke_at")
      woke && Time.iso8601(woke)
    end
  end
end
