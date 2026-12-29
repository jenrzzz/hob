module Sentinel
  module Native
    # display.show: something on one or more screens, until it expires.
    class DisplayShow < DisplayHandler
      CAPABILITY = {
        "name" => "display.show",
        "description" => "Put something on one or more e-ink screens: Markdown, an HTML fragment, an image, or a board " \
                         "by name (from display.boards: it is drawn live, as the rotation draws it, e.g. to bring up the " \
                         "calendar for ten minutes). It goes up " \
                         "at each screen's next wake (`appears_by`), not at once, and comes down when it expires. " \
                         "`interrupt` (the default) replaces the rotation until then; `rotate` joins it as one more slot. " \
                         "Screens are black and white and small: a heading and a few short lines read best. Use " \
                         "display.preview to see it first. Refused for a screen whose realm is below this request's " \
                         "clearance. Returns { posts: [#{POST_JSON} plus appears_by], notice }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "displays" => { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1, "description" => "Screen names, from display.list" },
            "title" => { "type" => "string", "description" => "A heading, and how the post is known (for a board, defaults to its name)" },
            **CONTENT,
            "board" => { "type" => "string", "description" => "Or a board's name: that board, live, for the post's ttl" },
            "ttl" => { "type" => "integer", "minimum" => 60, "description" => "Seconds until it comes down (default #{Displays::SCREEN_TTL.to_i})" },
            "priority" => { "enum" => DisplayPost::PRIORITIES, "description" => "interrupt (default) or rotate" }
          },
          "required" => %w[displays],
          "additionalProperties" => false
        }
      }.freeze

      def given_options
        super + %w[board]
      end

      def self.sink(request)
        display_sink(request.arguments["displays"], carries: ("a picture" if picture?(request.arguments)), board: request.arguments["board"])
      end

      # What a recalled release put up comes down.
      def self.recall(request)
        posts = DisplayPost.where(sentinel_request_id: request.id).to_a.reject(&:cleared_at)
        posts.each(&:clear!)
        "#{posts.size} #{'post'.pluralize(posts.size)}"
      end

      def call
        posts = Displays.post!(displays: displays!(arguments["displays"]), author: request.principal, clearance: realm,
                               role: "screen", title: arguments["title"].presence || arguments["board"], content: content,
                               priority: arguments["priority"].presence || "interrupt", ttl: arguments["ttl"], request_id: request.id)
        posted(posts)
      end
    end
  end
end
