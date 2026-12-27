module Sentinel
  module Native
    # What the artifacts.* handlers share (ARTIFACTS.md). They are thin:
    # Artifacts does the work, at the caller's clearance, so the artifacts
    # an agent can reach are the ones RLS shows it. Who publishes or remarks
    # is the request's principal and surface, never an argument. Everything
    # handed back carries Artifacts::NOTICE.
    class ArtifactsHandler < Base
      ARTIFACT = { "type" => "string", "description" => "The artifact's id, as artifacts.publish and artifacts.list give it" }.freeze
      VERSION = { "type" => "integer", "minimum" => 1, "description" => "A version of it; the current one when left out" }.freeze
      ANCHOR = {
        "type" => "object",
        "description" => "Where the remark points; left out, it is about the whole artifact. By the artifact's kind: " \
                         "text and page take { type: \"quote\", exact, prefix?, suffix? } (the words pointed at, and a " \
                         "little of the text before and after when the words occur more than once); image takes " \
                         "{ type: \"region\", x, y, w, h } (fractions of its width and height, from the top left); data " \
                         "takes { type: \"cell\", row?, column? } (the row counted from 1 with the header aside, the " \
                         "column by its name, or both)",
        "properties" => {
          "type" => { "type" => "string", "enum" => %w[quote region cell] },
          "exact" => { "type" => "string", "maxLength" => Artifacts::QUOTE_LIMIT },
          "prefix" => { "type" => "string" }, "suffix" => { "type" => "string" },
          "x" => { "type" => "number" }, "y" => { "type" => "number" }, "w" => { "type" => "number" }, "h" => { "type" => "number" },
          "row" => { "type" => "integer", "minimum" => 1 }, "column" => { "type" => "string" }
        },
        "required" => %w[type]
      }.freeze
      ARTIFACT_JSON = "{ id, title, kind (text, page, image or data), description, version, status (review, changes or " \
                      "accepted), made_by: { principal, surface }, for, decided_by, decided_at, links, realm, url, " \
                      "created_at, updated_at }".freeze
      VERSION_JSON = "{ version, media_type, filename, size, digest, note, made_by: { principal, surface }, created_at }".freeze
      REMARK_JSON = "{ id, version, reply_to, author: { principal, kind (person or agent), surface }, body, anchor, " \
                    "suggestion, verdict (accepted or changes: this remark ended a review), resolved, resolved_by, at }".freeze

      private

      def writer
        Artifacts::Writer.from(request)
      end

      def noticed(result)
        result.merge("notice" => Artifacts::NOTICE)
      end
    end
  end
end
