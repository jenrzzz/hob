# The household's page in a browser (HOME.md): a `browser` display, opened by
# a signed-in person at /home. It is a screen with room for everything, so
# nothing rotates: every board in its layout shows at once, each a panel,
# with the live posts agents and people put up above them.
#
#   Home.default_for(person)        → the home a person lands on, or nil
#   Home.find!(name)                → a home by name
#   Home.panels(display, now:)      → what the page shows, in order
#   Home.sealed(display, key)       → an agent's HTML, as a document for a sandboxed frame
#
# A panel is one of five things (PARTIALS): a grid of widgets, a frame around
# another page, prose, a picture, or a notice. What a panel reads of hob's own
# data it reads as an e-ink board does: at the display's realm, or the board
# owner's ceiling, or the viewer's clearance, whichever is lowest. Signing in
# says who is looking; the display's realm says what may be on the screen.
#
# An agent's words never run in hob's page. Markdown is rendered and scrubbed;
# HTML goes in a sandboxed frame with an origin of its own and no network
# (Home.sealed, HomeController#raw).
module Home
  class NotFound < StandardError; end

  COLUMNS = 4               # the page's columns on a wide screen; a slot's span counts these
  POLL = 30                 # seconds between an open page's looks
  WAITING = 6               # sentinel requests a `waiting` view lists
  AGENT_POSTS = 8           # household board posts an `agents` view lists
  CHART = [ 520, 230 ].freeze # a chart's drawing, before the page scales it to its cell
  DAYPLAN = 320             # pixels of hours in a calendar's days (Displays::Dayplan)
  PARTIALS = %w[widgets frame prose image notice].freeze
  # A view board is one widget of the same name, and these two exist only here.
  WIDGETS = (Displays::Widgets::TYPES + DisplayBoard::BROWSER_VIEWS).freeze

  # One panel on the page. `key` names it across reloads (the page swaps a
  # panel only when its HTML changed); `post` is set for something put up,
  # which a person may take down.
  Panel = Struct.new(:key, :title, :span, :partial, :locals, :by, :realm, :post, :emphasis, keyword_init: true)

  module_function

  def homes
    Display.active.where(kind: "browser").order(:name)
  end

  # A person's own home, or failing that the first there is.
  def default_for(person)
    homes.find_by(owner: person) || homes.first
  end

  def find!(name)
    homes.find_by(name: name.to_s) or raise NotFound, "no home #{name}"
  end

  # -> [Panel]. Interrupt posts first, newest on top; then the layout's open
  # slots in order; then posts that asked only to join it.
  def panels(display, now: Time.current)
    at = now.in_time_zone(Displays.zone)
    posts = display.posts.screen.live(now).includes(:author).order(created_at: :desc).to_a
    slots = display.rotation.select { |slot| Displays::Rotation.open?(slot, at) }
    boards = DisplayBoard.where(name: slots.map { |slot| slot["board"] } + posts.filter_map(&:board_name)).includes(:owner).index_by(&:name)
    shown = ->(name) { (board = boards[name]) && display.allows?(board.realm) ? board : nil }

    interrupts, joined = posts.partition { |post| post.priority == "interrupt" }
    post_panels = ->(list) { list.filter_map { |post| post_panel(display, post, shown, at) } }
    post_panels.(interrupts) +
      slots.filter_map { |slot| (board = shown.(slot["board"])) && board_panel(display, board, at, span: slot["span"]) } +
      post_panels.(joined)
  end

  def board_panel(display, board, now, span: nil, key: "board:#{board.name}", title: nil)
    partial, locals, natural = board_content(display, board, now)
    Panel.new(key: key, title: title || locals.delete(:title) || board.name.tr("-_", "  "), span: (span || natural).clamp(1, COLUMNS),
              partial: partial, locals: locals, by: (board.owner.name if board.owner.kind == "agent"), realm: board.realm)
  rescue Calendars::Error, Todos::Error, Displays::Error => e
    Rails.logger.warn("[home] #{display.label}: #{board.name}: #{e.message}")
    Panel.new(key: key, title: title || board.name, span: (span || 1).clamp(1, COLUMNS), partial: "notice",
              locals: { text: "This could not be read just now." }, realm: board.realm)
  end

  # A post: what it says, or the board it names, under the post's own title.
  # A board post whose board is gone, or above the display now, stands down.
  def post_panel(display, post, shown, now)
    panel = if post.board_name
      board = shown.(post.board_name) or return nil
      board_panel(display, board, now, key: "post:#{post.id}", title: post.title)
    else
      partial, locals = content(display, post.content, "post:#{post.id}", post.updated_at)
      Panel.new(key: "post:#{post.id}", title: post.title, span: 1, partial: partial, locals: locals, realm: post.realm)
    end
    panel.post = post
    panel.by = post.author&.name
    panel.emphasis = post.priority == "interrupt"
    panel
  end

  # -> [partial, locals, the span it takes when its slot does not say]
  def board_content(display, board, now)
    config = board.config
    case board.kind
    when "widgets"
      columns = (config["columns"] || 1).clamp(1, Displays::Widgets::MAX_COLUMNS)
      cells = Displays::Render.capped(display, board) { config["widgets"].map { |widget| cell(widget, now, columns) } }
      [ "widgets", { title: config["title"].presence, columns: columns, cells: cells }, columns ]
    when "view"
      widget = config.except("view").merge("type" => config["view"])
      cells = Displays::Render.capped(display, board) { [ cell(widget, now, 1) ] }
      [ "widgets", { title: config["title"].presence || view_title(widget), columns: 1, cells: cells, bare: true }, 1 ]
    when "grafana" then [ *tall(grafana(config), config), 2 ]
    when "url" then [ *tall(page_frame(config["url"]), config), 2 ]
    when "html" then [ *content(display, config.slice("html", "markdown"), "board:#{board.name}", board.updated_at), 1 ]
    when "image" then [ "image", { uri: "data:#{config['media_type']};base64,#{config['data']}" }, 1 ]
    end
  end

  # One widget, with what it reads of hob read now at the caller's clearance.
  def cell(widget, now, columns)
    type = widget["type"]
    data = case type
    when "calendar", "todos" then Live.read(widget, now)
    when "clock", "countdown" then Displays::Widgets.data(widget, now)
    when "waiting" then waiting
    when "agents" then { posts: BoardPost.includes(:sender_agent).order(created_at: :desc).limit(AGENT_POSTS).to_a }
    when "text" then { html: scrub(markdown(widget["markdown"])) }
    when "grafana" then grafana(widget).last
    end
    { type: type, widget: widget, data: data, span: (widget["span"] || 1).clamp(1, columns) }
  end

  def waiting
    { requests: SentinelRequest.pending.recent.includes(:capability, :principal).limit(WAITING).to_a,
      requests_waiting: SentinelRequest.pending.count,
      petitions_waiting: Petition.where(status: %w[pending failed]).count }
  end

  def view_title(widget)
    { "calendar" => "Calendar", "todos" => (widget["flagged"] ? "Flagged" : "Due soon"), "waiting" => "Waiting on you",
      "agents" => "The agents' board", "clock" => nil }[widget["type"]]
  end

  # Markdown, a picture, or an agent's HTML: a post's content, or an html
  # board's. `version` goes in the frame's address, so a changed document is
  # a changed panel.
  def content(display, content, key, version)
    if (image = content["image"])
      [ "image", { uri: "data:#{image['media_type']};base64,#{image['data']}" } ]
    elsif content["html"]
      [ "frame", { src: "/home/#{display.name}/sealed/#{key}?v=#{version.to_i}", sealed: true } ]
    else
      [ "prose", { html: scrub(markdown(content["markdown"])) } ]
    end
  end

  # The document a sealed frame loads for `key` ("post:<id>" or
  # "board:<name>"), or nil when the display shows no such thing. Whoever
  # wrote it wrote a program: the controller serves it sandboxed.
  def sealed(display, key)
    kind, id = key.to_s.split(":", 2)
    html = case kind
    when "post" then display.posts.screen.live.find_by(id: id)&.content&.[]("html")
    when "board"
      board = DisplayBoard.find_by(name: id, kind: "html")
      board.config["html"] if board && display.allows?(board.realm) && Displays.viewable_boards(display).include?(board)
    end
    html && SEALED_PAGE.sub("<!--content-->") { html }
  end

  # Around an agent's fragment: the page's type and colours, and a few lines
  # that tell the page outside how tall it is, which is all they can say.
  SEALED_PAGE = <<~HTML.freeze
    <!doctype html>
    <html><head><meta charset="utf-8">
    <style>
      :root { color-scheme: light dark; }
      html, body { margin: 0; background: transparent; }
      body { font: 15px/1.5 ui-sans-serif, system-ui, -apple-system, sans-serif; color: CanvasText; overflow-wrap: anywhere; }
      img, svg, canvas, video { max-width: 100%; }
    </style></head>
    <body><!--content-->
    <script>(function () {
      function tell() { parent.postMessage({ hob: "height", height: Math.ceil(document.documentElement.getBoundingClientRect().height) }, "*"); }
      new ResizeObserver(tell).observe(document.documentElement);
      window.addEventListener("load", tell);
    })();</script>
    </body></html>
  HTML

  def markdown(text)
    Kramdown::Document.new(text.to_s, input: "kramdown", auto_ids: false).to_html
  end

  # To structure and emphasis: no script, no style, no handlers. A picture's
  # address survives, and the page's own policy then loads only data: ones.
  def scrub(html)
    Rails::HTML::Sanitizer.best_supported_vendor.safe_list_sanitizer.new.sanitize(html).html_safe # rubocop:disable Rails/OutputSafety -- it is what the sanitizer left
  end

  # ---- frames: pages hob does not make --------------------------------------

  def grafana_base
    ENV["HOB_GRAFANA_URL"].presence&.chomp("/")
  end

  # Hosts a page here may frame: Grafana, and whatever HOB_HOME_FRAMES names.
  def frame_hosts
    hosts = ENV["HOB_HOME_FRAMES"].to_s.split(",").map(&:strip).reject(&:empty?)
    hosts << URI(grafana_base).host if grafana_base
    hosts.compact.uniq
  rescue URI::InvalidURIError
    hosts
  end

  # One Grafana panel, live, as the person's own Grafana session sees it:
  # hob holds no token for it and asks Grafana nothing.
  def grafana(config)
    base = grafana_base or return [ "notice", { text: "Grafana is not set up here (HOB_GRAFANA_URL)." } ]
    params = [ [ "orgId", 1 ], [ "panelId", config["panel"] ] ]
    (config["vars"] || {}).each { |name, value| Array(value).each { |v| params << [ "var-#{name}", v ] } }
    params += [ [ "from", config["from"].presence || "now-6h" ], [ "to", config["to"].presence || "now" ], [ "refresh", "1m" ] ]
    [ "frame", { src: "#{base}/d-solo/#{ERB::Util.url_encode(config['dashboard'])}/_?#{URI.encode_www_form(params)}&kiosk", grafana: true } ]
  end

  # A frame as tall as its board asks (`height`, in pixels), within reason.
  def tall(framed, config)
    partial, locals = framed
    locals = locals.merge(height: config["height"].clamp(80, 1600)) if partial == "frame" && config["height"].is_a?(Integer)
    [ partial, locals ]
  end

  def page_frame(url)
    uri = URI(url.to_s)
    return [ "frame", { src: url } ] if uri.scheme == "https" && frame_hosts.include?(uri.host)

    [ "notice", { text: "#{uri.host} is not a page this home may frame.", href: url } ]
  rescue URI::InvalidURIError
    [ "notice", { text: "That address could not be read." } ]
  end
end
