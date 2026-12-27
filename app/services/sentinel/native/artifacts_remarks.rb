module Sentinel
  module Native
    # artifacts.remarks: what was said about an artifact, from a cursor.
    class ArtifactsRemarks < ArtifactsHandler
      CAPABILITY = {
        "name" => "artifacts.remarks",
        "description" => "What was said about an artifact, oldest first: comments, redlines, replies and verdicts, each " \
                         "on the version it was made on. A remark with an `anchor` points at a place (a quote of the " \
                         "text, a region of a picture, a cell of a table); one with a `suggestion` is a redline, and " \
                         "the suggestion is what the anchored quote should say instead (an empty suggestion: cut it). " \
                         "A remark with `reply_to` answers that thread. One with a `verdict` ended a review: accepted, " \
                         "or changes for you to make. To act on a review: read with open: true, make the changes, " \
                         "publish the next version with artifacts.publish, and answer each thread with " \
                         "artifacts.remark saying what you did; the person resolves them. Pass the last next_since " \
                         "as `since` to read only what is new. Returns { artifact: { id, title, kind, version, status, " \
                         "url }, remarks: [#{REMARK_JSON}], next_since, notice }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "artifact" => ARTIFACT,
            "since" => { "type" => "string", "description" => "A cursor: an earlier read's next_since" },
            "open" => { "type" => "boolean", "description" => "true: only the threads nobody has resolved, with their replies" },
            "limit" => { "type" => "integer", "minimum" => 1, "maximum" => Artifacts::MAX_LIMIT, "description" => "Default #{Artifacts::DEFAULT_LIMIT}" }
          },
          "required" => %w[artifact],
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.remarks(arguments))
      end
    end
  end
end
