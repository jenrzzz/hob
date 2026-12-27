module Mcp
  module Tools
    # artifacts.resolve (ARTIFACTS.md): a thread is settled when a person
    # says so, never when the agent that answered it does.
    class ArtifactsResolve < Sentinel::Native::ArtifactsHandler
      TOOL = {
        "name" => "artifacts.resolve",
        "description" => "Mark a thread on an artifact settled, as the person, or open it again with resolved: false. " \
                         "`remark` is any remark in the thread. Returns { remark }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "artifact" => ARTIFACT,
            "remark" => { "type" => "string", "description" => "The id of a remark in the thread" },
            "resolved" => { "type" => "boolean", "description" => "false: open it again" }
          },
          "required" => %w[artifact remark],
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.resolve(arguments.except("resolved"), by: writer, resolved: arguments["resolved"] != false))
      end
    end
  end
end
