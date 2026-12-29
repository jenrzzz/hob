module Displays
  # A screen's rotation (DISPLAY.md, "Boards and rotations"): an ordered list
  # of slots, each a board for some seconds, some only in a window of the
  # week. Where the rotation is at any moment is arithmetic on the clock, not
  # state: the slots in their window, laid end to end from the epoch, so two
  # wakes a minute apart agree without remembering anything. The one thing
  # remembered is a display's `rotation_shift`, the seconds it runs ahead of
  # the clock because someone asked for the next board (Displays.advance!).
  #
  #   [{ "board" => "calendar", "seconds" => 300 },
  #    { "board" => "fleet", "seconds" => 300, "when" => { "days" => %w[mon tue wed thu fri], "from" => "09:00", "to" => "18:00" } },
  #    { "board" => "clock", "seconds" => 120, "when" => { "from" => "22:00", "to" => "07:00" } }]
  #
  # A window whose `from` is after its `to` runs overnight. Days are the day
  # the window opens on. A slot may also say `until` (an ISO 8601 time; it
  # drops out after) and `by` (the agent that added it, which alone may take
  # it out again; a slot without `by` is a person's). On a browser display
  # (HOME.md) every open slot shows at once, and `span` is how many of the
  # page's columns its board covers.
  module Rotation
    DAYS = %w[sun mon tue wed thu fri sat].freeze
    SECONDS = 30..86_400
    TIME = /\A([01]\d|2[0-3]):([0-5]\d)\z/
    MAX_SLOTS = 50
    SPANS = 1..4

    Slot = Struct.new(:board, :seconds, :remaining, :left, keyword_init: true)

    module_function

    def errors(rotation)
      return [ "must be a list of slots" ] unless rotation.is_a?(Array)
      return [ "has more than #{MAX_SLOTS} slots" ] if rotation.size > MAX_SLOTS

      rotation.each_with_index.flat_map do |slot, i|
        at = "slot #{i + 1}"
        next [ "#{at} must be { board, seconds, when }" ] unless slot.is_a?(Hash)

        problems = []
        unknown = slot.keys.map(&:to_s) - %w[board seconds when until by span]
        problems << "#{at} has unknown keys #{unknown.join(', ')}" if unknown.any?
        problems << "#{at} needs a board (a name)" unless slot["board"].is_a?(String) && slot["board"].present?
        problems << "#{at} seconds must be a whole number from #{SECONDS.min} to #{SECONDS.max}" unless slot["seconds"].is_a?(Integer) && SECONDS.cover?(slot["seconds"])
        problems.concat(window_errors(slot["when"], at)) if slot.key?("when")
        problems << "#{at} until must be an ISO 8601 time" if slot.key?("until") && time(slot["until"]).nil?
        problems << "#{at} span is #{SPANS.min} to #{SPANS.max}" if slot.key?("span") && !(slot["span"].is_a?(Integer) && SPANS.cover?(slot["span"]))
        problems << "#{at} by must be a principal's name" if slot.key?("by") && !(slot["by"].is_a?(String) && slot["by"].present?)
        problems
      end
    end

    def window_errors(window, at)
      return [ "#{at} when must be { days, from, to }" ] unless window.is_a?(Hash)

      problems = []
      unknown = window.keys.map(&:to_s) - %w[days from to]
      problems << "#{at} when has unknown keys #{unknown.join(', ')}" if unknown.any?
      if window.key?("days") && !(window["days"].is_a?(Array) && window["days"].any? && (window["days"] - DAYS).empty?)
        problems << "#{at} when.days must be some of #{DAYS.join(', ')}"
      end
      if window.key?("from") != window.key?("to")
        problems << "#{at} when needs both from and to, or neither"
      elsif window.key?("from") && !(window["from"].to_s.match?(TIME) && window["to"].to_s.match?(TIME))
        problems << "#{at} when.from and when.to are HH:MM"
      elsif window.key?("from") && window["from"] == window["to"]
        problems << "#{at} when.from and when.to must differ"
      end
      problems
    end

    # Whether a slot's window is open at `at` (a time in the household's zone),
    # and it has not run out.
    def open?(slot, at)
      return false if slot["until"] && (ends = time(slot["until"])) && ends <= at

      window = slot["when"] or return true
      days = window["days"]
      return days.nil? || days.include?(DAYS[at.wday]) unless window["from"]

      from, to = minutes(window["from"]), minutes(window["to"])
      now = at.hour * 60 + at.min
      if from < to
        (from...to).cover?(now) && (days.nil? || days.include?(DAYS[at.wday]))
      elsif now >= from
        days.nil? || days.include?(DAYS[at.wday])        # opened this evening
      elsif now < to
        days.nil? || days.include?(DAYS[(at.wday - 1) % 7]) # opened last evening
      else
        false
      end
    end

    # The slot on at `at`, and how many seconds it has left (no further than
    # the next time a window opens or closes, when the slots in play change).
    # `left` is what the slot itself has left, whatever the windows do.
    # nil when no slot's window is open.
    def at(rotation, at, shift: 0)
      at = at.in_time_zone(Displays.zone)
      slots = rotation.select { |slot| open?(slot, at) }
      return nil if slots.empty?

      total = slots.sum { |slot| slot["seconds"] }
      offset = (at.to_i + shift) % total
      slots.each do |slot|
        if offset < slot["seconds"]
          left = slot["seconds"] - offset
          return Slot.new(board: slot["board"], seconds: slot["seconds"], left: left, remaining: [ left, until_edge(rotation, at) ].min)
        end
        offset -= slot["seconds"]
      end
    end

    # Seconds until the next HH:MM any slot's window turns on, or midnight
    # (when a day-only window can change); at least one.
    def until_edge(rotation, at)
      edges = rotation.filter_map { |slot| slot["when"] }.flat_map { |w| [ w["from"], w["to"] ] }.compact.map { |t| minutes(t) }
      edges << 0
      now = at.hour * 3600 + at.min * 60 + at.sec
      edge = edges.map { |m| (m * 60 - now) % 86_400 }.reject(&:zero?).min || 86_400
      ends = rotation.filter_map { |slot| time(slot["until"]) if slot["until"] }.map { |t| (t - at).ceil }.select(&:positive?)
      ([ edge ] + ends).min
    end

    def time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError
      nil
    end

    def minutes(hhmm)
      h, m = hhmm.split(":").map(&:to_i)
      h * 60 + m
    end
  end
end
