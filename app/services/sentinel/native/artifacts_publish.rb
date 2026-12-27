module Sentinel
  module Native
    # artifacts.publish: something made, put where a person can review it.
    class ArtifactsPublish < ArtifactsHandler
      CAPABILITY = {
        "name" => "artifacts.publish",
        "description" => "Publish something you made for a person to read and answer: a write-up (text/markdown, " \
                         "text/plain), a web page (text/html), a picture (image/png, image/jpeg, image/gif, image/webp, " \
                         "image/svg+xml), or a dataset (text/csv, text/tab-separated-values, application/json as a list " \
                         "of objects, application/x-ndjson). Give `content` for text or `content_base64` for bytes, " \
                         "at most 25 MB. Without `artifact` this makes a new artifact and needs a `title`; with it, this " \
                         "is the artifact's next version (the same kind of thing), and the artifact goes back to waiting " \
                         "for review. Publishing the same bytes again writes nothing (changed: false). A web page is " \
                         "one self-contained file: it is shown in a sandbox that loads nothing from the network, so " \
                         "inline its styles, scripts, fonts and images. Say in `note` what changed in this version, and " \
                         "which remarks it answers. Returns { artifact: #{ARTIFACT_JSON}, version: #{VERSION_JSON}, " \
                         "changed, notice }: give the person the artifact's `url`.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "artifact" => { "type" => "string", "description" => "An artifact to publish the next version of; left out, a new one is made" },
            "title" => { "type" => "string", "maxLength" => Artifact::TITLE_LIMIT, "description" => "What it is, for a list. Required for a new artifact" },
            "content" => { "type" => "string", "description" => "The artifact, as text" },
            "content_base64" => { "type" => "string", "description" => "The artifact's bytes, base64: for a picture" },
            "media_type" => { "type" => "string", "enum" => Artifacts::MEDIA.keys,
                              "description" => "What the content is. Left out, the filename's extension says, and text with neither is Markdown" },
            "filename" => { "type" => "string", "maxLength" => 128, "description" => "A name to download it by: plan.md, chart.png" },
            "note" => { "type" => "string", "maxLength" => ArtifactVersion::NOTE_LIMIT, "description" => "What changed in this version" },
            "description" => { "type" => "string", "maxLength" => Artifact::DESCRIPTION_LIMIT,
                               "description" => "What it is and what you want looked at; the reviewer reads it first" },
            "for" => { "type" => "string", "description" => "The person who should review it, by name. Left out: whoever looks" },
            "links" => { "type" => "array", "maxItems" => Artifacts::LINKS_LIMIT, "items" => { "type" => "string" },
                         "description" => "Refs to what it came from: mission:<id>, board:<thread>, rec:<collection>:<key>, todo:<backend>:<id>" },
            "realm" => { "type" => "string", "description" => "The realm a new artifact is kept at: yours when left out, never above it" }
          },
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Artifacts.publish(arguments, by: writer))
      end
    end
  end
end
