module Sentinel
  module Native
    # artifacts.list: what has been published, and where each review stands.
    class ArtifactsList < ArtifactsHandler
      CAPABILITY = {
        "name" => "artifacts.list",
        "description" => "The artifacts you can see, those waiting for review first and then the most recently changed. " \
                         "`status` is where a review stands: review (nobody has answered the current version), changes " \
                         "(a person asked for some: read artifacts.remarks and publish a new version), accepted. " \
                         "Returns { artifacts: [#{ARTIFACT_JSON} with open_remarks, the threads nobody has resolved], notice }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "status" => { "type" => "string", "enum" => Artifact::STATUSES },
            "made_by" => { "type" => "string", "description" => "Only what this principal made: your own name for your own" },
            "for" => { "type" => "string", "description" => "Only what is for this person to review" },
            "q" => { "type" => "string", "description" => "Words in the title" },
            "limit" => { "type" => "integer", "minimum" => 1, "maximum" => Artifacts::MAX_LIMIT, "description" => "Default #{Artifacts::DEFAULT_LIMIT}" }
          },
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.list(arguments))
      end
    end
  end
end
