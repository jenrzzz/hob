module Displays
  # A board made of widgets (DISPLAY.md, "Widget boards"): a title and a grid
  # of up to MAX_WIDGETS cells, laid out at whatever size the display is.
  # Agents build these (display.board.put); a person can too.
  #
  #   { "title" => "Tuesday", "columns" => 2, "widgets" => [
  #       { "type" => "stat", "label" => "Inbox", "value" => "12" },
  #       { "type" => "calendar", "days" => 1 },
  #       { "type" => "list", "title" => "Pack", "items" => [ "passport", "charger" ], "span" => 2 } ] }
  #
  # Widgets carry what they say (text, stat, list, chart), read hob's own data when
  # drawn (calendar, todos, clock), or are pictures (grafana, image) that
  # limner draws and dithers at exactly their cell's size first, so the board
  # itself is only ever HTML with no network. Geometry is computed here in
  # pixels, not left to CSS, so a picture is drawn at the size it is shown.
  module Widgets
    TYPES = %w[text stat list chart progress countdown calendar todos clock grafana image].freeze
    PICTURES = %w[grafana image].freeze
    LIVE = %w[calendar todos clock countdown].freeze
    MAX_WIDGETS = 12
    MAX_COLUMNS = 4   # on a large landscape page; a small one takes 3, a portrait one 2 (or 3, large)
    LIMITS = { "title" => 60, "label" => 40, "value" => 24, "unit" => 12, "note" => 80, "markdown" => 2_000, "item" => 120 }.freeze
    MAX_ITEMS = 12
    KEYS = {
      "text" => %w[markdown title], "stat" => %w[label value unit note], "list" => %w[title items],
      "chart" => %w[title labels series unit min max],
      "progress" => %w[label value max unit note], "countdown" => %w[label date note],
      "calendar" => %w[title days style], "todos" => %w[title flagged due_days list tag], "clock" => %w[style],
      "grafana" => %w[title dashboard panel from to vars], "image" => %w[title data media_type]
    }.freeze
    TODO_ROWS = 8
    MAX_TALL = 3      # how many times the height of a plain row a widget's row may be

    Cell = Struct.new(:widget, :x, :y, :w, :h, keyword_init: true)
    Geometry = Struct.new(:cells, :header, :u, keyword_init: true)

    module_function

    # What is wrong with a board's config, as messages; [] when it is fine.
    def errors(config)
      return [ "must be an object" ] unless config.is_a?(Hash)

      problems = []
      unknown = config.keys - %w[title columns widgets mode css]
      problems << "has unknown keys #{unknown.join(', ')} (title, columns, widgets)" if unknown.any?
      problems << "title is at most #{LIMITS['title']} characters" if config["title"] && !short?(config["title"], LIMITS["title"])
      if config.key?("columns") && !(config["columns"].is_a?(Integer) && config["columns"].between?(1, MAX_COLUMNS))
        problems << "columns is 1 to #{MAX_COLUMNS}"
      end
      widgets = config["widgets"]
      return problems << "widgets must be a list of 1 to #{MAX_WIDGETS}" unless widgets.is_a?(Array) && widgets.size.between?(1, MAX_WIDGETS)

      widgets.each_with_index { |widget, i| problems.concat(widget_errors(widget, "widget #{i + 1}")) }
      problems
    end

    def widget_errors(widget, at)
      return [ "#{at} must be an object with a type" ] unless widget.is_a?(Hash)
      return [ "#{at} type must be one of #{TYPES.join(', ')}" ] unless TYPES.include?(widget["type"])

      type = widget["type"]
      problems = []
      unknown = widget.keys - %w[type span tall] - KEYS[type]
      problems << "#{at} (#{type}) has unknown keys #{unknown.join(', ')}; it takes #{(KEYS[type] + %w[span tall]).join(', ')}" if unknown.any?
      problems << "#{at} tall is 1 to #{MAX_TALL}" if widget.key?("tall") && !(widget["tall"].is_a?(Integer) && widget["tall"].between?(1, MAX_TALL))
      problems << "#{at} span is 1 to #{MAX_COLUMNS}" if widget.key?("span") && !(widget["span"].is_a?(Integer) && widget["span"].between?(1, MAX_COLUMNS))
      %w[title label unit note].each do |key|
        problems << "#{at} #{key} is at most #{LIMITS[key]} characters" if widget.key?(key) && !short?(widget[key], LIMITS[key])
      end
      case type
      when "text"
        problems << "#{at} needs markdown, at most #{LIMITS['markdown']} characters" unless short?(widget["markdown"], LIMITS["markdown"], present: true)
      when "stat"
        problems << "#{at} needs a label" unless short?(widget["label"], LIMITS["label"], present: true)
        problems << "#{at} needs a value, at most #{LIMITS['value']} characters" unless short?(widget["value"].is_a?(Numeric) ? widget["value"].to_s : widget["value"], LIMITS["value"], present: true)
      when "list"
        items = widget["items"]
        unless items.is_a?(Array) && items.size.between?(1, MAX_ITEMS) && items.all? { |item| short?(item, LIMITS["item"], present: true) }
          problems << "#{at} needs items: 1 to #{MAX_ITEMS} strings of at most #{LIMITS['item']} characters"
        end
      when "calendar"
        problems << "#{at} days is 1 to 7" if widget.key?("days") && !(widget["days"].is_a?(Integer) && widget["days"].between?(1, 7))
        problems << "#{at} style is one of #{Pages::CALENDAR_STYLES.join(', ')}" if widget.key?("style") && !Pages::CALENDAR_STYLES.include?(widget["style"])
      when "clock"
        problems << "#{at} style is one of #{Clockface::STYLES.join(', ')}" if widget.key?("style") && !Clockface::STYLES.include?(widget["style"])
      when "progress"
        problems << "#{at} needs a label" unless short?(widget["label"], LIMITS["label"], present: true)
        problems << "#{at} needs a value, a number" unless widget["value"].is_a?(Numeric)
        problems << "#{at} max is a number above 0" if widget.key?("max") && !(widget["max"].is_a?(Numeric) && widget["max"].positive?)
      when "countdown"
        problems << "#{at} needs a label" unless short?(widget["label"], LIMITS["label"], present: true)
        problems << "#{at} needs a date (2027-01-15)" unless date(widget["date"])
      when "todos"
        problems << "#{at} due_days is 0 to 30" if widget.key?("due_days") && !(widget["due_days"].is_a?(Integer) && widget["due_days"].between?(0, 30))
      when "grafana"
        unless widget["dashboard"].is_a?(String) && widget["dashboard"].present? && widget["panel"].is_a?(Integer)
          problems << "#{at} needs dashboard (a uid) and panel (a number)"
        end
      when "chart"
        problems.concat(Chart.errors(widget, at))
      when "image"
        problems.concat(DisplayBoard.image_errors(widget.slice("data", "media_type")).map { |m| "#{at} #{m}" })
      end
      problems
    end

    def short?(value, max, present: false)
      return !present if value.nil?

      value.is_a?(String) && value.length <= max && (!present || value.strip.present?)
    end

    def date(value)
      value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(value) : nil
    rescue Date::Error
      nil
    end

    # The columns a page of this size takes, whatever a board asks for.
    def max_columns(width, height)
      roomy = [ width, height ].min >= 600
      width >= height ? (roomy ? 4 : 3) : (roomy ? 3 : 2)
    end

    def volatile?(config)
      Array(config["widgets"]).any? { |widget| widget.is_a?(Hash) && widget["type"] == "grafana" }
    end

    # Where each widget goes on this display, in pixels before rotation. A
    # portrait panel takes at most two columns.
    def geometry(display, config)
      width, height = display.width, display.height
      u = Displays.unit(width, height)
      pad, gap = (1.2 * u).round, (0.8 * u).round
      header = config["title"].present? ? (2.6 * u).round : 0
      columns = (config["columns"] || 1).clamp(1, max_columns(width, height))
      rows = flow(config["widgets"], columns)
      count = rows.size
      top = pad + (header.positive? ? header + gap : 0)
      # A row is as tall as its tallest widget asks (`tall`), against the others.
      weights = rows.map { |row| row.map { |widget, _| (widget["tall"] || 1).clamp(1, MAX_TALL) }.max }
      each = (height - top - pad - (count - 1) * gap) / weights.sum.to_f
      col_w = ((width - 2 * pad - (columns - 1) * gap) / columns.to_f).floor
      y = top
      cells = rows.each_with_index.flat_map do |row, r|
        col = 0
        row_h = (each * weights[r]).floor
        placed = row.map do |widget, span|
          cell = Cell.new(widget: widget, x: pad + col * (col_w + gap), y: y, w: span * col_w + (span - 1) * gap, h: row_h)
          col += span
          cell
        end
        y += row_h + gap
        placed
      end
      Geometry.new(cells: cells, header: header, u: u)
    end

    # Widgets into rows, left to right, a widget that does not fit starting
    # the next row; the last in a row widens to fill it.
    def flow(widgets, columns)
      rows = [ [] ]
      used = 0
      widgets.each do |widget|
        span = (widget["span"] || 1).clamp(1, columns)
        if used + span > columns
          rows << []
          used = 0
        end
        rows.last << [ widget, span ]
        used += span
      end
      rows.each do |row|
        spare = columns - row.sum(&:last)
        row[-1] = [ row[-1][0], row[-1][1] + spare ] if spare.positive?
      end
      rows
    end

    # The pixels a picture widget has: its cell, less its title's label.
    def picture_size(cell, u)
      label = cell.widget["title"].present? ? (1.6 * u + 2).round : 0 # pictures are labelled only by their title
      [ cell.w, [ cell.h - label, 1 ].max ]
    end

    # The lines of a list a cell has room for, under its label.
    def rows(cell, u)
      ((cell.h - 1.9 * u) / (1.62 * u)).floor.clamp(2, 24)
    end

    # How a calendar widget is drawn in a cell: as it asks, or as days of
    # blocks where there is room for them and a list where there is not.
    def calendar_style(widget, cell, u)
      widget["style"].presence || (cell.h >= 14 * u && cell.w >= 12 * u ? "timeline" : "agenda")
    end

    # The data a live widget shows, read now at the caller's clearance.
    # `rows` is how many lines its cell can show, when the caller knows.
    def data(widget, now, rows: TODO_ROWS)
      case widget["type"]
      when "calendar"
        widget["style"] == "month" ? Pages.calendar_month(widget, now) : Pages.calendar_days(widget.merge("days" => widget["days"] || 1), now)
      when "todos" then Pages.todo_items(widget, now, limit: rows)
      when "clock" then { now: now, about: Clockface.about(now) }
      when "countdown" then countdown(widget, now)
      end
    end

    # { days, number, unit, on }: whole days from today, so it is right all day.
    def countdown(widget, now)
      day = date(widget["date"])
      days = (day - now.to_date).to_i
      number, unit = case days
      when 0 then [ "Today", nil ]
      when 1 then [ "Tomorrow", nil ]
      when -1 then [ "Yesterday", nil ]
      else [ days.abs.to_s, days.positive? ? "days" : "days ago" ]
      end
      { days: days, number: number, unit: unit, on: day.strftime(day.year == now.year ? "%A, %B %-d" : "%B %-d, %Y") }
    end

    # How full a progress widget's bar is, 0 to 1.
    def fraction(widget)
      (widget["value"].to_f / (widget["max"] || 100).to_f).clamp(0.0, 1.0)
    end
  end
end
