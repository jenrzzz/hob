module Sentinel
  module Native
    # shell.save_image: an image hob holds, put in a file on a machine.
    class ShellSaveImage < ShellHandler
      CAPABILITY = {
        "name" => "shell.save_image",
        "description" => "Save an image to a file on a machine you may use (shell.hosts), as the login: a picture " \
                         "someone sent you, or one a tool showed you. Name it by its digest, the sha256:... it is " \
                         "labelled with where you saw it. The bytes land as they are (PNG, JPEG, GIF or WebP), so give " \
                         "the path a matching extension; the directory is made if it is missing, and a file already " \
                         "there is replaced. Returns { host, path, bytes, media_type, notice }. A file under a directory the " \
                         "machine serves to the internet is published the moment it lands: a picture someone sent " \
                         "you goes there only when they asked for exactly that.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "digest" => { "type" => "string", "pattern" => "^sha256:[0-9a-f]{64}$", "description" => "The image's sha256:..." },
            "path" => PATH,
            "host" => HOST,
            "mode" => { "type" => "string", "pattern" => "^[0-7]{3,4}$", "description" => "Permissions to set, octal: 644, 600" }
          },
          "required" => %w[digest path],
          "additionalProperties" => false
        }
      }.freeze

      def call
        noticed(Shells.save_image(digest: require_argument(:digest), path: require_argument(:path), host: arguments["host"],
                                  mode: arguments["mode"]))
      end
    end
  end
end
