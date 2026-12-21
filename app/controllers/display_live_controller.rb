# A screen's content in a browser (DISPLAY.md, "In a browser"): what the
# display shows now, as the HTML limner would have photographed, at the
# panel's own size before rotation. A board limner draws from a URL or from
# Grafana has no HTML of hob's, so its newest frame stands in, as an image.
#
# GET /displays/:token/live           what it shows now
# GET /displays/:token/live/:board    one of the boards it could show (in its
#                                     rotation or a live post), whether or not
#                                     it is up now; any other name is not found
#
# Above the frame, a link to each of those boards and back to now.
#
# The content may be an agent's HTML, written for limner's sealed Chromium.
# It goes in a sandboxed srcdoc frame (its own origin, no script, no form,
# no navigating the page around it), and the Content-Security-Policy loads
# nothing but inline styles and data: images, so it is as sealed here as in
# limner. The page around it is hob's: it reloads itself when what the
# screen shows should change, and at least every REFRESH_MAX seconds so
# live data stays live. A view is not a wake: the display's sleep and its
# frames are left alone.
class DisplayLiveController < DisplayDeviceController
  REFRESH_MAX = 300
  POLICY = "default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; " \
           "frame-ancestors 'self'".freeze

  def show
    as_display(params[:token]) do
      next render(plain: "not found", status: :not_found) if @display.revoked?
      next render(plain: "#{@display.label} is a reader, not a screen", status: :not_found) unless @display.screen? || @display.pending?

      boards = @display.screen? ? Displays.viewable_boards(@display) : []
      if params[:board]
        board = boards.find { |b| b.name == params[:board] } or next render(plain: "not found", status: :not_found)
        showing = Displays::Showing.new(source: "board:#{board.id}", title: board.name, remaining: REFRESH_MAX)
      else
        showing = Displays.now(@display)
      end
      content, size = content_for(showing)
      page(content, size: size, title: "#{@display.label}: #{showing.title}", boards: boards,
                                 refresh: showing.remaining.to_i.clamp(Display::MIN_SLEEP, REFRESH_MAX))
    rescue Displays::Error, Calendars::Error, Todos::Error => e
      Rails.logger.warn("[displays] #{@display.label}: live: #{e.message}")
      page(notice("This screen could not be drawn just now."), size: [ @display.width, @display.height ], title: @display.label, refresh: Display::MIN_SLEEP,
                                                               boards: boards || [], status: :service_unavailable)
    end
  end

  private

  # The HTML for what is showing, laid out at the display's size, or its
  # newest frame as an image when hob has no HTML for it. A frame is the
  # panel's picture, so a rotated display's is shown as the panel holds it.
  # -> [html, [width, height]]
  def content_for(showing)
    html = Displays::Render.request_for(@display, showing.source).body.dig("source", "html")
    return [ html, [ @display.width, @display.height ] ] if html

    frame = @display.frames.find_by(source: showing.source)
    return [ notice("#{showing.title} is not drawn yet."), [ @display.width, @display.height ] ] unless frame

    width, height = @display.panel_size
    [ "<!doctype html><body style=\"margin:0\"><img alt=\"\" width=\"#{width}\" height=\"#{height}\" " \
      "src=\"data:#{frame.media_type};base64,#{Base64.strict_encode64(frame.bytes)}\"></body>", [ width, height ] ]
  end

  def notice(text)
    "<!doctype html><body style=\"margin:0;padding:2em;font:1.2em sans-serif\">#{CGI.escapeHTML(text.to_s)}</body>"
  end

  # Now, then each board by name; the one on the page is not a link.
  def nav(boards)
    return "" if boards.empty?

    links = [ [ "now", display_live_path(params[:token]), params[:board].nil? ] ] +
            boards.map { |b| [ b.name, display_live_board_path(params[:token], b.name), params[:board] == b.name ] }
    items = links.map do |label, href, here|
      here ? "<b>#{CGI.escapeHTML(label)}</b>" : "<a href=\"#{CGI.escapeHTML(href)}\">#{CGI.escapeHTML(label)}</a>"
    end
    "<nav>#{items.join(' · ')}</nav>"
  end

  def page(content, size:, title:, refresh:, boards: [], status: :ok)
    width, height = size
    response.headers["Content-Security-Policy"] = POLICY
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["X-Robots-Tag"] = "noindex"
    render status: status, html: <<~HTML.html_safe # rubocop:disable Rails/OutputSafety -- the content is escaped into a sandboxed srcdoc
      <!doctype html>
      <html>
      <head>
      <meta charset="utf-8">
      <meta http-equiv="refresh" content="#{refresh}">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>#{CGI.escapeHTML(title.to_s)}</title>
      <style>
        html, body { margin: 0; min-height: 100vh; background: #d8d8d8; }
        body { display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 12px; }
        nav { font: 14px/1.4 system-ui, sans-serif; text-align: center; padding: 0 1em; }
        nav a { color: #000; }
        iframe { flex: none; border: 0; outline: 1px solid #000; background: #fff; }
      </style>
      </head>
      <body>
      #{nav(boards)}
      <iframe sandbox title="#{CGI.escapeHTML(title.to_s)}" width="#{width}" height="#{height}" srcdoc="#{CGI.escapeHTML(content.to_s)}"></iframe>
      </body>
      </html>
    HTML
  end
end
