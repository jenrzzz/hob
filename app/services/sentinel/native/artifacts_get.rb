module Sentinel
  module Native
    # artifacts.get: one artifact, and a version's text.
    class ArtifactsGet < ArtifactsHandler
      CAPABILITY = {
        "name" => "artifacts.get",
        "description" => "One artifact: where its review stands, every version's note, and the text of one version " \
                         "(the current one unless `version` says) when it is text, a page or data, up to " \
                         "#{Artifacts::CONTENT_LIMIT} characters (truncated: true past that). A picture's bytes are not " \
                         "handed back. Pass content: false for the facts alone. Returns { artifact: #{ARTIFACT_JSON}, " \
                         "version: #{VERSION_JSON}, versions: [the same, every one], content, truncated, open_remarks, notice }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "artifact" => ARTIFACT, "version" => VERSION,
            "content" => { "type" => "boolean", "description" => "false: leave the text out" }
          },
          "required" => %w[artifact],
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.get(arguments))
      end
    end
  end
end
