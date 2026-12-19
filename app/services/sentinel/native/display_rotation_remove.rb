module Sentinel
  module Native
    # display.rotation.remove: a slot the agent added, taken out.
    class DisplayRotationRemove < DisplayHandler
      CAPABILITY = {
        "name" => "display.rotation.remove",
        "description" => "Take a board out of a screen's rotation: only a slot you added. The board itself stays " \
                         "(display.board.delete removes it). Returns { display, removed: slot, rotation }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => { "display" => { "type" => "string" }, "board" => { "type" => "string" } },
          "required" => %w[display board],
          "additionalProperties" => false
        }
      }.freeze

      def call
        display = display!(arguments["display"])
        slot = Displays.remove_slot!(display, arguments["board"].to_s, by: request.principal)
        { "display" => display.name, "removed" => slot, "rotation" => display.reload.rotation }
      end
    end
  end
end
