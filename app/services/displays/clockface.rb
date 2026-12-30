module Displays
  # The time, as an e-ink screen can honestly tell it (DISPLAY.md, "The
  # clock"). A frame is drawn up to a minute before the wake that takes it,
  # and stays up until the next wake, five minutes on or more, so the minute
  # it was drawn at is wrong for most of the time anyone looks at it. This
  # says the time to the nearest quarter hour, in words and as an hour hand
  # with no minute hand: as much as the screen knows, and no more.
  #
  # It has a second use. A frame that reads "half past three" is the same
  # frame for fifteen minutes, so the panel is not redrawn, and does not
  # flash, until there is something new to say.
  module Clockface
    HOURS = %w[twelve one two three four five six seven eight nine ten eleven].freeze
    QUARTER = 15 * 60
    STYLES = %w[about dial date digital].freeze

    About = Struct.new(:words, :part, :at, :angle, keyword_init: true)

    module_function

    # -> About: `words` ("half past three"), `part` of the day ("afternoon"),
    # `at` the quarter hour it means, `angle` of the hour hand in degrees.
    def about(now)
      at = now.change(sec: 0) + ((now.min * 60 + now.sec) / QUARTER.to_f).round * QUARTER - now.min * 60
      hour = ->(h) { h % 24 == 0 ? "midnight" : h % 24 == 12 ? "noon" : HOURS[h % 12] }
      words = case at.min
      when 0 then at.hour % 12 == 0 ? hour.(at.hour) : "#{hour.(at.hour)} o’clock"
      when 15 then "quarter past #{hour.(at.hour)}"
      when 30 then "half past #{hour.(at.hour)}"
      else "quarter to #{hour.(at.hour + 1)}"
      end
      About.new(words: words, part: part(at), at: at, angle: (at.hour % 12 + at.min / 60.0) * 30)
    end

    def part(at)
      case at.hour
      when 5...12 then "morning"
      when 12...17 then "afternoon"
      when 17...21 then "evening"
      else "night"
      end
    end

    # A dial with an hour hand and no minute hand, `size` pixels square. The
    # hand takes the page's accent, which is red where the panel has red.
    def dial(size, angle)
      c = size / 2.0
      r = c - size * 0.04
      stroke = [ size * 0.03, 2 ].max.round(1)
      ticks = (0...12).map do |i|
        a = i * 30 * Math::PI / 180
        long = (i % 3).zero?
        inner = r - size * (long ? 0.11 : 0.06)
        %(<line x1="#{(c + inner * Math.sin(a)).round(1)}" y1="#{(c - inner * Math.cos(a)).round(1)}" ) +
          %(x2="#{(c + (r - stroke) * Math.sin(a)).round(1)}" y2="#{(c - (r - stroke) * Math.cos(a)).round(1)}" ) +
          %(stroke-width="#{(long ? stroke * 1.3 : stroke * 0.7).round(1)}"/>)
      end
      a = angle * Math::PI / 180
      reach = r * 0.58
      %(<svg xmlns="http://www.w3.org/2000/svg" class="dial" width="#{size}" height="#{size}" viewBox="0 0 #{size} #{size}" ) +
        %(fill="none" stroke="currentColor" stroke-linecap="round">) +
        %(<circle cx="#{c}" cy="#{c}" r="#{(r - stroke / 2).round(1)}" stroke-width="#{stroke}"/>#{ticks.join}) +
        %(<line class="hand" x1="#{c}" y1="#{c}" x2="#{(c + reach * Math.sin(a)).round(1)}" y2="#{(c - reach * Math.cos(a)).round(1)}" ) +
        %(stroke-width="#{(stroke * 2.4).round(1)}"/><circle class="hub" cx="#{c}" cy="#{c}" r="#{(stroke * 1.6).round(1)}" stroke="none"/></svg>)
    end
  end
end
