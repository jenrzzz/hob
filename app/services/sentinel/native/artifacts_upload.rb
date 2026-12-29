module Sentinel
  module Native
    # artifacts.upload: leave to publish a file, whose bytes then go around
    # the model (ARTIFACTS.md, "A file too big to pass through a model").
    class ArtifactsUpload < ArtifactsHandler
      PUBLISH = ArtifactsPublish::CAPABILITY.dig("input_schema", "properties")

      CAPABILITY = {
        "name" => "artifacts.upload",
        "description" => "Publish a file without passing its bytes through you: a picture, a dataset, a large web page. " \
                         "Takes what artifacts.publish takes, the content aside, and returns { upload: { url, path, " \
                         "method, content_type, max_bytes, expires_at }, media_type, artifact }: an address that takes " \
                         "the file once. Send the file itself there, with no key: curl -sS -X POST -H 'Content-Type: " \
                         "application/octet-stream' --data-binary @chart.png \"<url>\" (when there is no `url`, `path` " \
                         "is on the hob you are talking to). That answers as artifacts.publish does, { artifact, " \
                         "version, changed }: give the person the artifact's `url`. What the file is comes from " \
                         "`media_type` or the `filename`'s extension, one of which is required. Without `artifact` this " \
                         "makes a new artifact and needs a `title`; with it, the file is the artifact's next version. " \
                         "The address is good for #{ArtifactUpload::TTL.inspect} and for one publish; an upload hob " \
                         "turns down (the wrong kind of bytes, say) leaves it good for another try. For text you " \
                         "have already written, artifacts.publish is one step fewer.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => PUBLISH.slice(*Artifacts::UPLOAD_ATTRIBUTES).merge(
            "media_type" => PUBLISH["media_type"].merge("description" => "What the file is. Left out, the filename's extension says"),
            "filename" => PUBLISH["filename"].merge("description" => "The file's name: chart.png, rows.csv")
          ),
          "additionalProperties" => false
        }
      }.freeze

      def call
        Artifacts.upload(arguments, by: writer)
      end
    end
  end
end
