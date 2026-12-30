module Sentinel
  module Native
    # What the display.* handlers share (DISPLAY.md, "Agents"). Displays are
    # named by name; a post is made at the request's clearance, and
    # Displays.post! refuses a display below it.
    class DisplayHandler < Base
      CONTENT = {
        "markdown" => { "type" => "string", "description" => "What to show, in Markdown" },
        "html" => { "type" => "string", "description" => "Or an HTML fragment. It is drawn with no network and no JavaScript; " \
                                                         "inline styles and data: images only. Colours go to the display's nearest ink " \
                                                         "(display.list has each display's `palette`): on bwry, pure red and yellow print; " \
                                                         "on bw, anything not dark is white. var(--accent) and var(--hi) are the panel's " \
                                                         "red and yellow where it has them, and black and white where it does not" },
        "image" => { "type" => "object", "description" => "Or an image, drawn to fit the panel and dithered to its inks",
                     "properties" => { "data" => { "type" => "string", "description" => "base64" },
                                       "media_type" => { "enum" => DisplayBoard::IMAGE_TYPES } },
                     "required" => %w[data media_type], "additionalProperties" => false }
      }.freeze
      POST_JSON = "{ id, display, role, title, priority, realm, author, content, until, cleared_at, created_at }".freeze
      BOARD_JSON = "{ id, name, kind, realm, owner, stale_after, config, in_rotations: [display names] }".freeze
      WIDGET = {
        "type" => "object",
        "description" => "One widget. text { markdown }; stat { label, value, unit?, note? }; list { title?, items: [strings] }; " \
                         "chart { title?, labels: [x labels], series: [{ label?, values: [numbers or null], style?: line|bar }] " \
                         "(1 to 3, a value per label), unit?, min?, max? }: black lines and bars with every value written on them; " \
                         "progress { label, value, max? (default 100), unit?, note? }: a bar part full; " \
                         "countdown { label, date (2027-01-15), note? }: whole days until, or since; " \
                         "calendar { title?, days? (1-7, default 1), style?: timeline (days as blocks down the hours) | agenda (a list) | month; " \
                         "left out, a cell with room draws the timeline and a small one the list }; " \
                         "todos { title?, flagged?, due_days?, list?, tag? }; " \
                         "clock { style?: about (default: the time to the quarter hour, in words, since a screen redraws only every few minutes) " \
                         "| dial | date | digital }; " \
                         "grafana { title?, dashboard (uid), panel (id), from?, to?, vars? }; image { title?, data (base64), media_type }. " \
                         "Any widget may take span (columns it covers) and tall (1 to 3: its row is that many times a plain row's height; " \
                         "give a calendar timeline 2). calendar, todos, clock and countdown are read live each time the board " \
                         "is drawn; text, stat, list, chart and progress show what you put, until you put the board again.",
        "properties" => {
          "type" => { "enum" => Displays::Widgets::TYPES }, "span" => { "type" => "integer", "minimum" => 1, "maximum" => Displays::Widgets::MAX_COLUMNS },
          "tall" => { "type" => "integer", "minimum" => 1, "maximum" => Displays::Widgets::MAX_TALL },
          "style" => { "type" => "string" }, "date" => { "type" => "string" },
          "title" => { "type" => "string" }, "markdown" => { "type" => "string" }, "label" => { "type" => "string" },
          "value" => { "type" => [ "string", "number" ] }, "unit" => { "type" => "string" }, "note" => { "type" => "string" },
          "items" => { "type" => "array", "items" => { "type" => "string" } }, "days" => { "type" => "integer" },
          "flagged" => { "type" => "boolean" }, "due_days" => { "type" => "integer" }, "list" => { "type" => "string" },
          "tag" => { "type" => "string" }, "dashboard" => { "type" => "string" }, "panel" => { "type" => "integer" },
          "from" => { "type" => "string" }, "to" => { "type" => "string" }, "vars" => { "type" => "object" },
          "data" => { "type" => "string" }, "media_type" => { "enum" => DisplayBoard::IMAGE_TYPES },
          "labels" => { "type" => "array", "items" => { "type" => "string" } },
          "series" => { "type" => "array", "items" => {
            "type" => "object", "additionalProperties" => false, "required" => %w[values],
            "properties" => { "label" => { "type" => "string" }, "style" => { "enum" => Displays::Chart::STYLES },
                              "values" => { "type" => "array", "items" => { "type" => [ "number", "null" ] } } }
          } },
          "min" => { "type" => "number" }, "max" => { "type" => "number" }
        },
        "required" => %w[type],
        "additionalProperties" => false
      }.freeze
      LAYOUT = {
        "title" => { "type" => "string", "description" => "A heading across the top (optional)" },
        "columns" => { "type" => "integer", "minimum" => 1, "maximum" => Displays::Widgets::MAX_COLUMNS,
                       "description" => "How many columns the widgets flow into, left to right (default 1). A screen takes as many as it has " \
                                        "room for: 3 on a small landscape panel, 2 in portrait, 4 on a large one (trmnl_x)" },
        "widgets" => { "type" => "array", "items" => WIDGET, "minItems" => 1, "maxItems" => Displays::Widgets::MAX_WIDGETS }
      }.freeze

      # Where a post to these displays lands: the lowest of them, which is the
      # widest audience. nil when one is not a display (the handler says so).
      def self.display_sink(names, carries: nil, board: nil)
        names = Array(names).map(&:to_s).uniq
        displays = Display.where(name: names).to_a
        return nil if displays.empty? || displays.size != names.size

        lowest = displays.min_by(&:realm_rank)
        Release::Sink.new(realm: lowest.realm, label: displays.map { |d| "#{d.label}, a #{d.realm} #{d.roles.join(' and ')}" }.join("; "),
                          audience: displays.map { |d| audience(d) }.uniq.join(" "), unread: carries,
                          note: board.presence && board_note(board.to_s, lowest.realm))
      end

      # A request that names a board carries only the name. A board kept at
      # or below where the request lands is already there for that audience
      # to see, and what it says is not this request's to answer for. One
      # kept higher is not put up at all: the handler will not find it.
      def self.board_note(name, realm)
        board = DisplayBoard.find_by(name: name)
        if board && Display.rank(board.realm) <= Display.rank(realm)
          "The board #{name} is already kept at #{board.realm}, at or below the destination. Its contents are not part of " \
            "this request and are not going down with it: judge only the fields above."
        else
          "No board #{name} is kept at or below #{realm}, so this request will put nothing up."
        end
      end

      # Who sees a display: anyone near it, and whatever its owner has said
      # about where it sits (`hob:display:audience`).
      def self.audience(display)
        [ display.screen? ? "Anyone in the room with #{display.label} can read it." : "Whoever picks up #{display.label} can read it.",
          display.config["audience"].presence ].compact.join(" ")
      end

      def self.picture?(arguments)
        arguments["image"].present? || Array(arguments["widgets"]).any? { |w| w.is_a?(Hash) && w["type"] == "image" }
      end

      private

      def displays!(names)
        names = Array(names).map(&:to_s).uniq
        raise Displays::Invalid, "name at least one display (display.list has them)" if names.empty?

        found = Display.where(name: names).index_by(&:name)
        missing = names - found.keys
        raise Displays::NotFound, "no display #{missing.join(', ')} (display.list has them)" if missing.any?

        names.map { |name| found[name] }
      end

      def display!(name)
        displays!([ name ]).first
      end

      def board!(name)
        DisplayBoard.find_by(name: name.to_s) or raise Displays::NotFound, missing_board(name.to_s)
      end

      # A released request looks for the board below where it was asked
      # from. One kept higher is there, but not for this: say how to fix it.
      def missing_board(name)
        above = request.released? && Clearance.with(request.realm) { DisplayBoard.find_by(name: name) }
        return "no board #{name} (display.boards has them)" unless above

        "#{name} is kept at #{above.realm}, above #{realm}, where this would put it. " \
          "#{above.owned_by?(request.principal) ? 'Put it again (display.board.put) and it is made' : 'Its owner can put it again'} at #{realm}"
      end

      def board_json(board)
        board.as_json.merge("in_rotations" => Displays.rotations_with(board))
      end

      def layout
        arguments.slice("title", "columns", "widgets").compact
      end

      def content
        given = arguments.slice(*given_options, "url").compact
        raise Displays::Invalid, "give exactly one of #{given_options.join(', ')}" unless given.size == 1

        given
      end

      def given_options
        %w[markdown html image]
      end

      def posted(posts)
        { "posts" => posts.map { |post| post.as_json.merge(appears_by: Displays.next_wake_at(post.display).iso8601) },
          "notice" => Displays::NOTICE }
      end
    end
  end
end
