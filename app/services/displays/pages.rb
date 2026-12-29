module Displays
  # The HTML hob hands limner (DISPLAY.md): a board's view over hob's own
  # data, a post, the setup screen. Laid out at the display's size before
  # rotation; app/views/layouts/display.html.erb is the frame around them.
  # Views read data at whatever clearance the caller set (Displays::Render
  # caps it at the display's realm), so what they show is what RLS allows.
  module Pages
    CALENDAR_DAYS = 2
    TODO_LIMIT = 14

    module_function

    def setup(display)
      page(display, "setup", friendly_id: display.friendly_id || "—")
    end

    def clock(display, now: Time.current)
      page(display, "clock", now: now.in_time_zone(Displays.zone))
    end

    def view(board, display, now: Time.current)
      now = now.in_time_zone(Displays.zone)
      case board.config["view"]
      when "clock" then clock(display, now: now)
      when "calendar" then calendar(board, display, now)
      when "todos" then todos(board, display, now)
      else raise Displays::Invalid, "#{board.name} is an unknown view #{board.config['view'].inspect}"
      end
    end

    # html, markdown, or an image: a post's content, or an html board's.
    def content(content, display, title: nil, meta: nil)
      if (image = content["image"])
        page(display, "post", image: "data:#{image['media_type']};base64,#{image['data']}")
      else
        page(display, "post", title: title, meta: meta, body: body_html(content))
      end
    end

    def body_html(content)
      html = content["html"] || content["extracted"] || Kramdown::Document.new(content["markdown"].to_s, input: "kramdown", auto_ids: false).to_html
      html.html_safe # rubocop:disable Rails/OutputSafety -- drawn by limner with no network and no JavaScript, for one panel
    end

    def calendar(board, display, now)
      page(display, "calendar", now: now, **calendar_days(board.config, now))
    end

    def todos(board, display, now)
      page(display, "todos", now: now, title: board.config["title"].presence || "To do", **todo_items(board.config, now))
    end

    # A widget board (Displays::Widgets): each cell at its pixel place, live
    # widgets' data read now, pictures already drawn by limner (data: URIs
    # keyed by cell index).
    def widgets(config, display, now: Time.current, pictures: {})
      now = now.in_time_zone(Displays.zone)
      geometry = Widgets.geometry(display, config)
      cells = geometry.cells.each_with_index.map do |cell, i|
        widget = cell.widget
        { cell: cell, type: widget["type"], widget: widget, picture: pictures[i],
          data: Widgets::LIVE.include?(widget["type"]) ? Widgets.data(widget, now) : nil,
          body: widget["type"] == "text" ? body_html("markdown" => widget["markdown"]) : nil }
      end
      page(display, "widgets", title: config["title"], now: now, cells: cells, geometry: geometry)
    end

    # { days: [[label, [{ when, title, location }]]], unavailable: [...] }
    def calendar_days(config, now)
      days = (config["days"] || CALENDAR_DAYS).to_i.clamp(1, 7)
      from = now.beginning_of_day
      answer = Calendars.events("from" => from.to_date.iso8601, "to" => (from + days.days).to_date.iso8601,
                                **config.slice("calendar", "backend").transform_keys(&:to_s))
      grouped = answer["events"].group_by { |event| event_day(event) }
      labels = (0...days).map do |i|
        date = from.to_date + i
        label = i.zero? ? "Today" : i == 1 ? "Tomorrow" : date.strftime("%A")
        events = (grouped[date] || []).reject { |event| ended?(event, now) && i.zero? }
        [ label, events.map { |event| { when: event_when(event), title: event["title"].presence || "Busy", location: event["location"] } } ]
      end
      { days: labels, unavailable: unavailable(answer) }
    end

    # { todos: [{ id, title, flagged, when }], unavailable: [...] }
    def todo_items(config, now, limit: TODO_LIMIT)
      filters = { "status" => "open", "sort" => "due", "limit" => limit }
      filters["flagged"] = true if config["flagged"]
      filters["due_before"] = (now + (config["due_days"] || 2).to_i.days).iso8601 unless config["flagged"]
      filters.merge!(config.slice("list", "tag", "backend"))
      answer = Todos.list(filters)
      todos = answer["todos"].map do |todo|
        due = todo["due_at"] && Time.zone.parse(todo["due_at"]).in_time_zone(Displays.zone)
        when_text = if due.nil? then ""
        elsif due.to_date == now.to_date then due.strftime("%-H:%M")
        elsif due < now then "late"
        else due.strftime("%a")
        end
        { id: todo["id"], title: todo["title"], flagged: todo["flagged"], when: when_text }
      end
      { todos: todos, unavailable: unavailable(answer) }
    end

    def page(display, template, assigns)
      width, height = display.width, display.height
      ActionController::Base.render(template: "displays/#{template}", layout: "display",
                                    assigns: assigns.merge(display_width: width, display_height: height))
    end

    def unavailable(answer)
      Array(answer["unavailable"]).map { |u| u.is_a?(Hash) ? u["backend"] || u["name"] : u.to_s }.compact
    end

    def event_day(event)
      event["all_day"] ? Date.parse(event["start"].to_s) : Time.zone.parse(event["start"].to_s).in_time_zone(Displays.zone).to_date
    end

    def ended?(event, now)
      !event["all_day"] && event["end"].present? && Time.zone.parse(event["end"].to_s) < now
    end

    def event_when(event)
      return "all day" if event["all_day"]

      Time.zone.parse(event["start"].to_s).in_time_zone(Displays.zone).strftime("%-H:%M")
    end
  end
end
