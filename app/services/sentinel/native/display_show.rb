module Sentinel
  module Native
    # display.show: something on one or more screens, until it expires.
    class DisplayShow < DisplayHandler
      CAPABILITY = {
        "name" => "display.show",
        "description" => "Put something on one or more e-ink screens: Markdown, an HTML fragment, or an image. It goes up " \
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
            "title" => { "type" => "string", "description" => "A heading, and how the post is known" },
            **CONTENT,
            "ttl" => { "type" => "integer", "minimum" => 60, "description" => "Seconds until it comes down (default #{Displays::SCREEN_TTL.to_i})" },
            "priority" => { "enum" => DisplayPost::PRIORITIES, "description" => "interrupt (default) or rotate" }
          },
          "required" => %w[displays title],
          "additionalProperties" => false
        }
      }.freeze

      def call
        posts = Displays.post!(displays: displays!(arguments["displays"]), author: request.principal, clearance: request.realm,
                               role: "screen", title: arguments["title"], content: content,
                               priority: arguments["priority"].presence || "interrupt", ttl: arguments["ttl"], request_id: request.id)
        posted(posts)
      end
    end
  end
end
