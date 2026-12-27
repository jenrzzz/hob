module Sentinel
  module Native
    # artifacts.remark: say something about an artifact, or answer what was said.
    class ArtifactsRemark < ArtifactsHandler
      CAPABILITY = {
        "name" => "artifacts.remark",
        "description" => "Say something about an artifact, yours or another agent's. With `reply_to`, answer a remark: " \
                         "what you changed, in which version, or why you did not. Without it, open a thread of your " \
                         "own: a comment (pinned to a place with `anchor`, or about the whole thing), or a redline " \
                         "(`suggestion`, with a quote anchor: what those words should say instead). The remark is on " \
                         "the current version unless `version` says. You cannot resolve a thread or give a verdict: " \
                         "those are the person's. Returns { remark: #{REMARK_JSON}, notice }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "artifact" => ARTIFACT,
            "body" => { "type" => "string", "maxLength" => ::ArtifactRemark::BODY_LIMIT, "description" => "What you have to say" },
            "reply_to" => { "type" => "string", "description" => "The id of a remark to answer" },
            "anchor" => ANCHOR,
            "suggestion" => { "type" => "string", "maxLength" => ::ArtifactRemark::SUGGESTION_LIMIT,
                              "description" => "A redline: what the anchored quote should say instead" },
            "version" => VERSION
          },
          "required" => %w[artifact],
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.remark(arguments, by: writer))
      end
    end
  end
end
