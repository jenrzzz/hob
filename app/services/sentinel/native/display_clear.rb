module Sentinel
  module Native
    # display.clear: take a post down before it expires.
    class DisplayClear < DisplayHandler
      CAPABILITY = {
        "name" => "display.clear",
        "description" => "Take down posts before they expire: on a screen, the rotation comes back at its next wake; in a " \
                         "reader, the document leaves its next delivery. Only posts you made, unless you are a person. " \
                         "Returns { cleared: [#{POST_JSON}] }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => { "posts" => { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1, "description" => "Post ids, from display.show or display.send" } },
          "required" => %w[posts],
          "additionalProperties" => false
        }
      }.freeze

      def call
        ids = Array(arguments["posts"]).map(&:to_s)
        posts = DisplayPost.where(id: ids).to_a
        missing = ids - posts.map(&:id)
        raise Displays::NotFound, "no post #{missing.join(', ')}" if missing.any?

        unless request.principal.kind == "human"
          others = posts.reject { |post| post.author_id == request.principal.id }
          raise Displays::Forbidden, "#{others.map(&:id).join(', ')} #{others.one? ? 'is' : 'are'} not yours" if others.any?
        end
        posts.each { |post| post.clear! if post.cleared_at.nil? }
        { "cleared" => posts.map(&:as_json) }
      end
    end
  end
end
