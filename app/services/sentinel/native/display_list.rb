module Sentinel
  module Native
    # display.list: where an agent could put something.
    class DisplayList < DisplayHandler
      CAPABILITY = {
        "name" => "display.list",
        "description" => "List the household's e-ink displays: screens (a frame at a time, from a rotation of boards, " \
                         "unless a post interrupts) and readers (which receive documents as an EPUB at their next wake). " \
                         "`can_post` is whether this request's clearance may put something on it: anyone in the room can " \
                         "read a screen, so nothing above a display's realm goes on it. `read_first` marks one below this " \
                         "request that your grant can still reach: what you send there is read before it goes up. `showing` is what is up now, " \
                         "when you may see it, and `posts` the live posts on it (ids for display.clear; `yours` marks your own). " \
                         "`width` and `height` are the page a frame is laid out on, in CSS pixels; `palette` is what the panel prints: " \
                         "bw, grey4, grey16, or bwry (black, white, red, yellow), or `colour` for a browser display, where HTML is a live page. " \
                         "Returns { displays: [{ name, model, roles, width, height, palette, realm, max_sleep, can_post, read_first?, " \
                         "next_wake_at, last_seen_at, showing?, rotation?, posts?: [{ id, title, priority, author, until, yours }] }], notice }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => { "type" => "object", "properties" => {}, "additionalProperties" => false }
      }.freeze

      def call
        reach = ->(display, capability) { Release.open?(agent: request.principal, capability: capability, from: request.realm, to: display.realm) }
        displays = Display.active.order(:name).map do |display|
          entry = { "name" => display.name, "model" => display.model, "roles" => display.roles, "width" => display.width,
                    "height" => display.height, "palette" => display.browser? ? "colour" : display.palette, "realm" => display.realm, "max_sleep" => display.max_sleep,
                    "can_post" => display.allows?(request.realm), "next_wake_at" => Displays.next_wake_at(display).iso8601,
                    "last_seen_at" => display.last_seen_at&.iso8601 }
          # Below this request, but the agent's grant can release to it.
          if !entry["can_post"] && (reach.(display, "display.show") || reach.(display, "display.send"))
            entry.merge!("can_post" => true, "read_first" => true)
          end
          if entry["can_post"]
            entry["rotation"] = display.rotation
            entry["showing"] = Displays.now(display).title if display.screen?
            entry["posts"] = display.posts.live.includes(:author).order(:created_at).map do |post|
              { "id" => post.id, "title" => post.title, "role" => post.role, "priority" => post.priority, "author" => post.author&.name,
                "until" => post.until.iso8601, "yours" => post.author_id == request.principal.id }
            end
          end
          entry
        end
        { "displays" => displays, "notice" => Displays::NOTICE }
      end
    end
  end
end
