module Sentinel
  module Native
    # display.send: a document for one or more readers' next delivery.
    class DisplaySend < DisplayHandler
      CAPABILITY = {
        "name" => "display.send",
        "description" => "Send a document to one or more e-ink readers: Markdown, an HTML fragment, an image, or a URL " \
                         "(hob fetches the page from the public internet and keeps its readable part). Each reader " \
                         "gets everything sent to it, newest first, as one EPUB at its next wake (`appears_by`); a sent " \
                         "document stays in it until it expires. Refused for a reader whose realm is below this request's " \
                         "clearance. Returns { posts: [#{POST_JSON} plus appears_by], notice }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "displays" => { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1, "description" => "Reader names, from display.list" },
            "title" => { "type" => "string", "description" => "The chapter's title" },
            **CONTENT,
            "url" => { "type" => "string", "description" => "Or a page to fetch and send as an article" },
            "ttl" => { "type" => "integer", "minimum" => 60, "description" => "Seconds it stays in the reader's post (default #{Displays::READER_TTL.to_i})" }
          },
          "required" => %w[displays title],
          "additionalProperties" => false
        }
      }.freeze

      def self.sink(request)
        display_sink(request.arguments["displays"], carries: ("a picture" if picture?(request.arguments)))
      end

      def self.recall(request)
        DisplayShow.recall(request)
      end

      def call
        posts = Displays.post!(displays: displays!(arguments["displays"]), author: request.principal, clearance: realm,
                               role: "reader", title: arguments["title"], content: content, ttl: arguments["ttl"],
                               request_id: request.id)
        posted(posts)
      end

      private

      def given_options
        %w[markdown html image url]
      end
    end
  end
end
