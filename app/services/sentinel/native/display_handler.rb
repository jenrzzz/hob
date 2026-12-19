module Sentinel
  module Native
    # What the display.* handlers share (DISPLAY.md, "Agents"). Displays are
    # named by name; a post is made at the request's clearance, and
    # Displays.post! refuses a display below it.
    class DisplayHandler < Base
      CONTENT = {
        "markdown" => { "type" => "string", "description" => "What to show, in Markdown" },
        "html" => { "type" => "string", "description" => "Or an HTML fragment. It is drawn with no network and no JavaScript; " \
                                                         "inline styles and data: images only" },
        "image" => { "type" => "object", "description" => "Or an image, drawn to fit the panel and dithered to black and white",
                     "properties" => { "data" => { "type" => "string", "description" => "base64" },
                                       "media_type" => { "enum" => DisplayBoard::IMAGE_TYPES } },
                     "required" => %w[data media_type], "additionalProperties" => false }
      }.freeze
      POST_JSON = "{ id, display, role, title, priority, realm, author, content, until, cleared_at, created_at }".freeze

      private

      def displays!(names)
        names = Array(names).map(&:to_s).uniq
        raise Displays::Invalid, "name at least one display (display.list has them)" if names.empty?

        found = Display.where(name: names).index_by(&:name)
        missing = names - found.keys
        raise Displays::NotFound, "no display #{missing.join(', ')} (display.list has them)" if missing.any?

        names.map { |name| found[name] }
      end

      def content
        given = arguments.slice("markdown", "html", "image", "url").compact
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
