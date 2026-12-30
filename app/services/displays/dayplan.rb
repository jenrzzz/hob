module Displays
  # A calendar drawn as days (DISPLAY.md, "The calendar"): a column for each
  # day, hours running down it, every event a block where it falls and as
  # long as it lasts. What a list makes a person read, this shows: how full
  # the day is, when the next gap comes, what collides.
  #
  # This is only the arithmetic. It places everything in pixels down a grid
  # `height` tall and leaves the widths to the page, so the same plan is
  # drawn by an e-ink frame and by the home page (displays/_dayplan), each
  # with its own stylesheet.
  #
  #   Dayplan.layout(days, now, height: 300, line: 20)
  #
  # `days` is Pages.calendar_days' [[label, events, date]]. `line` is the
  # least an event may be tall, so its title can be read: a ten-minute call
  # is drawn a line high.
  module Dayplan
    MORNING = 8          # the hours a day shows at least: 8 to 18
    EVENING = 18
    LEAST = 6            # and never fewer hours than this
    NOW_STEP = 10 * 60   # the now line moves in steps, so a frame is not redrawn for a minute's passing
    SHORT = 30 * 60      # an event with no end is taken to be this long
    ALL_DAY = 2          # all-day events named above a column; the rest are counted

    Plan = Struct.new(:from, :to, :height, :line, :hours, :columns, :all_day_rows, keyword_init: true)
    Column = Struct.new(:label, :date, :today, :all_day, :more, :blocks, :now, keyword_init: true)
    Block = Struct.new(:top, :height, :lane, :lanes, :event, :ended, :current, keyword_init: true)

    module_function

    def layout(days, now, height:, line:)
      today = now.to_date
      timed = ->(events) { events.reject { |event| event[:all_day] } }
      # A single day that is today starts at the hour before now: what is left of it.
      only_today = days.size == 1 && days.first[2] == today
      all = days.flat_map { |_, events, _| timed.(events) }
      all = all.reject { |event| event[:ended] } if only_today
      from = ([ MORNING ] + all.map { |event| event[:start].hour }).min
      to = ([ EVENING ] + all.map { |event| last_hour(event) }).max
      if only_today
        from = [ from, now.hour - 1 ].max
        to = [ to, now.hour + 2 ].max
      end
      to = [ to, 24 ].min
      from = [ [ from, to - LEAST ].min, 0 ].max
      per_hour = height / (to - from).to_f
      y = ->(time, date) { ((hours_into(time, date) - from) * per_hour).clamp(0, height) }

      columns = days.map do |label, events, date|
        blocks = timed.(events).filter_map do |event|
          top = y.(event[:start], date)
          bottom = y.(event[:end] || event[:start] + SHORT, date)
          next if bottom <= 0 || top >= height

          tall = [ bottom - top, line ].max
          top = [ top, height - tall ].min
          Block.new(top: top.round, height: tall.round, event: event, ended: event[:ended],
                    current: !event[:ended] && date == today && event[:start] <= now)
        end
        whole = events.select { |event| event[:all_day] }
        at = date == today ? hours_into(Time.at((now.to_i / NOW_STEP) * NOW_STEP).in_time_zone(now.time_zone), date) : nil
        Column.new(label: label, date: date, today: date == today, all_day: whole.first(ALL_DAY), more: [ whole.size - ALL_DAY, 0 ].max,
                   blocks: lanes(blocks), now: (at && at.between?(from, to) ? ((at - from) * per_hour).round : nil))
      end
      step = [ 1, 2, 3, 4, 6 ].find { |hours| hours * per_hour >= line * 1.5 } || 6
      hours = (from..to).step(step).map { |hour| [ hour, ((hour - from) * per_hour).round ] }
      Plan.new(from: from, to: to, height: height, line: line, hours: hours, columns: columns,
               all_day_rows: columns.map { |column| column.all_day.size + (column.more.positive? ? 1 : 0) }.max.to_i)
    end

    # Blocks that overlap share their column's width: each takes the first
    # lane free at its top, and every block in a run of overlapping ones is
    # told how many lanes the run needed.
    def lanes(blocks)
      blocks = blocks.sort_by { |block| [ block.top, -block.height ] }
      run, ends, run_end = [], [], 0
      close = lambda do
        run.each { |block| block.lanes = ends.size }
        run, ends = [], []
      end
      blocks.each do |block|
        close.call if run.any? && block.top >= run_end
        lane = ends.index { |bottom| bottom <= block.top } || ends.size
        ends[lane] = block.top + block.height
        block.lane = lane
        run << block
        run_end = [ run_end, block.top + block.height ].max
      end
      close.call
      blocks
    end

    # Hours since `date` began, so an event that runs past midnight ends at 24.
    def hours_into(time, date)
      return 24.0 if time.to_date > date
      return 0.0 if time.to_date < date

      time.hour + time.min / 60.0
    end

    def last_hour(event)
      ends = event[:end] || event[:start] + SHORT
      return 24 if ends.to_date > event[:start].to_date

      ends.min.zero? ? ends.hour : ends.hour + 1
    end
  end
end
