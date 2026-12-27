module Mcp
  module Tools
    # artifacts.decide (ARTIFACTS.md): the end of a review, which is a
    # person's to give and so is no agent's capability.
    class ArtifactsDecide < Sentinel::Native::ArtifactsHandler
      TOOL = {
        "name" => "artifacts.decide",
        "description" => "End the review of an artifact's current version, as the person: `accepted`, or `changes` " \
                         "for its maker to make. `body` is what to tell the maker. Only when the person has said " \
                         "which. Returns { artifact, remark }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "artifact" => ARTIFACT,
            "verdict" => { "type" => "string", "enum" => ::ArtifactRemark::VERDICTS },
            "body" => { "type" => "string", "maxLength" => ::ArtifactRemark::BODY_LIMIT }
          },
          "required" => %w[artifact verdict],
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.decide(arguments, by: writer))
      end
    end
  end
end
