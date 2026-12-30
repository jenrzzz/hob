module Displays
  # A source, drawn for a display (DISPLAY.md, "Frames: limner"). A source is
  # what a display might show: the setup screen, the clock, a board, a post.
  # ensure! keeps the display's frame for that source current: a request
  # that is the same as last time is not sent again, a board is re-read only
  # once its stale_after has passed, and a volatile one (a Grafana panel, a
  # URL) is photographed again whatever hob would send.
  #
  # Runs at the clearance the caller set; a board's data is read at the
  # display's realm or its owner's ceiling, whichever is lower, so a
  # household screen shows household todos, whoever owns it.
  module Render
    CLOCK_STALE = 60
    # How long a Grafana panel gets to draw before limner photographs it, when
    # the board does not say: Grafana paints a spinner first, and a panel
    # caught straight after load is that spinner.
    GRAFANA_WAIT = { "ms" => 5000 }.freeze

    Request = Struct.new(:body, :realm, :title, :volatile, keyword_init: true)

    module_function

    # -> the display's DisplayFrame for `source`, rendered if it had to be.
    def ensure!(display, source, now: Time.current)
      frame = display.frames.find_by(source: source)
      return frame if frame && fresh?(frame, source, now)

      request = request_for(display, source, now: now)
      digest = DisplayFrame.digest_of(JSON.generate(request.body))
      if frame && frame.source_digest == digest && !request.volatile
        frame.update_columns(rendered_at: now)
        return frame
      end

      bytes = Limner.render(request.body)
      store!(display, source, request, digest, bytes, now)
    end

    # Draw without keeping: display.preview, and the admin pages.
    def preview(display, source, now: Time.current)
      Limner.render(request_for(display, source, now: now).body.merge("format" => "png"))
    end

    # What limner is sent for `source`. Reads hob's own data for a view board.
    def request_for(display, source, now: Time.current)
      kind, id = source.split(":", 2)
      case kind
      when "setup"
        Request.new(body: body(display, { "html" => Pages.setup(display) }), realm: lowest_realm, title: "setup")
      when "clock"
        Request.new(body: body(display, { "html" => Pages.clock(display, now: now) }), realm: lowest_realm, title: "clock")
      when "board"
        board = DisplayBoard.find_by(id: id) or raise Displays::NotFound, "no board #{id}"
        board_request(display, board, now)
      when "post"
        post = display.posts.find_by(id: id) or raise Displays::NotFound, "no post #{id}"
        mode = post.content["image"] ? "dither" : "threshold"
        html = Pages.content(post.content, display, title: post.title, meta: post.author&.name)
        Request.new(body: body(display, { "html" => html }, mode: mode), realm: post.realm, title: post.title)
      else
        raise Displays::Invalid, "unknown source #{source.inspect}"
      end
    end

    def board_request(display, board, now)
      mode = board.config["mode"]
      source = case board.kind
      when "view"
        capped(display, board) { { "html" => Pages.view(board, display, now: now) } }
      when "html"
        { "html" => Pages.content(board.config.slice("html", "markdown"), display, title: board.config["title"]) }
      when "image"
        mode ||= "dither"
        { "html" => Pages.content({ "image" => board.config.slice("data", "media_type") }, display) }
      when "url"
        { "url" => board.config["url"] }
      when "grafana"
        mode ||= "dither"
        { "grafana" => grafana(board.config) }
      when "widgets"
        capped(display, board) { { "html" => Pages.widgets(board.config, display, now: now, pictures: pictures(display, board.config)) } }
      end
      extra = board.config.slice("css", "wait")
      extra["wait"] ||= GRAFANA_WAIT if board.kind == "grafana"
      Request.new(body: body(display, source, mode: mode || "threshold").merge(extra), realm: board.realm,
                  title: board.name, volatile: board.volatile?)
    end

    # A panel is drawn in the household's zone (HOB_TIME_ZONE), not the
    # dashboard's or limner's browser's, which is UTC: its time axis and a
    # range like now/d agree with the clock beside it.
    def grafana(config)
      config.slice("dashboard", "panel", "vars", "from", "to").merge("timezone" => Displays.zone.tzinfo.name)
    end

    # Each picture widget drawn by limner at its cell's size, dithered, as a
    # data: URI the board's own HTML can show with no network. One limner
    # cannot draw is left out, and its cell says so.
    def pictures(display, config)
      geometry = Widgets.geometry(display, config)
      geometry.cells.each_with_index.each_with_object({}) do |(cell, i), drawn|
        widget = cell.widget
        next unless Widgets::PICTURES.include?(widget["type"])

        width, height = Widgets.picture_size(cell, geometry.u)
        source = if widget["type"] == "grafana"
          { "grafana" => grafana(widget) }
        else
          frame = Struct.new(:width, :height, :palette).new(width, height, display.palette)
          { "html" => Pages.content({ "image" => widget.slice("data", "media_type") }, frame) }
        end
        request = inks(display, { "source" => source, "width" => width, "height" => height, "rotate" => 0,
                                  "mode" => "dither", "format" => "png" })
        request["wait"] = GRAFANA_WAIT if widget["type"] == "grafana"
        bytes = Limner.render(request)
        drawn[i] = { uri: "data:image/png;base64,#{Base64.strict_encode64(bytes)}", width: width, height: height }
      rescue Displays::Unavailable => e
        Rails.logger.warn("[displays] #{display.label}: widget #{i + 1}: #{e.message}")
      end
    end

    def body(display, source, mode: "threshold")
      request = { "source" => source, "width" => display.width, "height" => display.height, "rotate" => display.rotate,
                  "mode" => mode, "format" => display.frame_format }
      request["max_bytes"] = display.max_frame_bytes if display.max_frame_bytes
      inks(display, request)
    end

    # What the panel prints and how finely: its greys or its colours, and the
    # panel's pixels to each of the page's. Said only where it is not limner's
    # default, so a plain panel's request is what it always was.
    def inks(display, request)
      request["depth"] = display.depth
      request["palette"] = display.palette if display.colour?
      request["scale"] = display.scale if display.scale > 1
      request
    end

    # Read a board's data at the display's realm, or its owner's ceiling if
    # that is lower: never above what either may see.
    def capped(display, board, &block)
      current = ActiveRecord::Base.connection.select_value("SELECT current_setting('app.clearance', true)").presence
      ceiling = [ display.realm, board.owner.max_clearance, current ].compact.min_by { |realm| Display.rank(realm) || -1 }
      Clearance.with(ceiling, &block)
    end

    def fresh?(frame, source, now)
      kind, id = source.split(":", 2)
      case kind
      when "setup", "post" then true # the request is cheap to rebuild and only changes with the row: checked below
      when "clock" then frame.rendered_at > now - CLOCK_STALE
      when "board"
        board = DisplayBoard.find_by(id: id)
        board.nil? || (frame.rendered_at > now - board.stale_after && frame.updated_at >= board.updated_at)
      else false
      end && !changed_since?(frame, kind, id)
    end

    # A post or the setup screen is redrawn only when its row changed.
    def changed_since?(frame, kind, id)
      case kind
      when "post" then frame.display.posts.where(id: id).where("updated_at > ?", frame.updated_at).exists?
      when "setup" then frame.display.updated_at > frame.updated_at
      else false
      end
    end

    def store!(display, source, request, digest, bytes, now)
      frame = display.frames.find_or_initialize_by(source: source)
      frame.update!(source_digest: digest, digest: DisplayFrame.digest_of(bytes), media_type: media_type(bytes),
                    bytes: bytes, title: request.title, realm: request.realm, rendered_at: now)
      frame
    end

    def media_type(bytes)
      bytes.start_with?("\x89PNG".b) ? "image/png" : "image/bmp"
    end

    def lowest_realm
      Realm.order(:rank).pick(:slug)
    end
  end
end
