module Sentinel
  module Native
    # display.rotation.add: a board into a screen's rotation.
    class DisplayRotationAdd < DisplayHandler
      CAPABILITY = {
        "name" => "display.rotation.add",
        "description" => "Put a board into a screen's rotation, as one more slot after the rest, or change a slot you put " \
                         "there before. Your board or anyone's, as long as it is at or below the screen's realm, on a screen " \
                         "you may post to. `when` limits it to a window of the week; `until` takes it out at a time. You can " \
                         "take out only slots you added (display.rotation.remove), never a person's. Returns { display, " \
                         "slot: { board, seconds, when?, until?, by }, rotation }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "display" => { "type" => "string", "description" => "A screen's name, from display.list" },
            "board" => { "type" => "string", "description" => "A board's name, from display.boards" },
            "seconds" => { "type" => "integer", "minimum" => Displays::Rotation::SECONDS.min, "maximum" => Displays::Rotation::SECONDS.max,
                           "description" => "How long it stays up each time round (default #{Displays::ROTATE_SECONDS})" },
            "when" => { "type" => "object", "description" => "Only in this window: { days?: [sun..sat], from?: HH:MM, to?: HH:MM }, household time",
                        "properties" => { "days" => { "type" => "array", "items" => { "enum" => Displays::Rotation::DAYS } },
                                          "from" => { "type" => "string" }, "to" => { "type" => "string" } },
                        "additionalProperties" => false },
            "until" => { "type" => "string", "description" => "ISO 8601 time it leaves the rotation (default: it stays)" }
          },
          "required" => %w[display board],
          "additionalProperties" => false
        }
      }.freeze

      def self.sink(request)
        display_sink([ request.arguments["display"] ], board: request.arguments["board"])
      end

      def call
        display = display!(arguments["display"])
        slot = Displays.add_slot!(display, board!(arguments["board"]), by: request.principal, clearance: realm,
                                  seconds: arguments["seconds"], window: arguments["when"], ends: arguments["until"])
        { "display" => display.name, "slot" => slot, "rotation" => display.reload.rotation }
      end
    end
  end
end
