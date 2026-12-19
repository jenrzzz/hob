module Sentinel
  module Native
    # display.preview: what something would look like, without posting it.
    class DisplayPreview < DisplayHandler
      CAPABILITY = {
        "name" => "display.preview",
        "description" => "Draw Markdown, an HTML fragment, an image, widgets, or a board exactly as a screen would show " \
                         "it, and return the picture without putting it up. Use it to check a layout fits before " \
                         "display.show or display.board.put: give `widgets` (with `columns` and `title`) as you would put them. " \
                         "Returns { display, width, height } and the image.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "display" => { "type" => "string", "description" => "Whose size and panel to draw it for, from display.list" },
            "title" => { "type" => "string" },
            **CONTENT,
            "columns" => LAYOUT["columns"],
            "widgets" => LAYOUT["widgets"].merge("description" => "Or widgets, as display.board.put takes them"),
            "board" => { "type" => "string", "description" => "Or a board's name: how it looks on this display now" }
          },
          "required" => %w[display],
          "additionalProperties" => false
        }
      }.freeze

      def call
        display = displays!([ arguments["display"] ]).first
        bytes = if arguments["widgets"]
          problems = Displays::Widgets.errors(layout)
          raise Displays::Invalid, problems.join("; ") if problems.any?

          draft = DisplayBoard.new(name: "preview", kind: "widgets", owner: request.principal, realm: request.realm, config: layout)
          Displays::Limner.render(Displays::Render.board_request(display, draft, Time.current).body.merge("format" => "png"))
        elsif arguments["board"]
          board = DisplayBoard.find_by(name: arguments["board"]) or raise Displays::NotFound, "no board #{arguments['board']}"
          raise Displays::Forbidden, "#{board.name} is above #{display.name}'s realm" unless display.allows?(board.realm)

          Displays::Render.preview(display, "board:#{board.id}")
        else
          html = Displays::Pages.content(content, display, title: arguments["title"], meta: request.principal.name)
          mode = arguments["image"] ? "dither" : "threshold"
          Displays::Limner.render(Displays::Render.body(display, { "html" => html }, mode: mode).merge("format" => "png"))
        end
        width, height = display.panel_size
        { "display" => display.name, "width" => width, "height" => height,
          IMAGES => [ { "data" => Base64.strict_encode64(bytes), "mimeType" => "image/png" } ] }
      end
    end
  end
end
