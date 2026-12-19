module Sentinel
  module Native
    # display.board.put: a widget board, made or changed.
    class DisplayBoardPut < DisplayHandler
      CAPABILITY = {
        "name" => "display.board.put",
        "description" => "Make a widget board, or change one you made, by name: a heading and up to " \
                         "#{Displays::Widgets::MAX_WIDGETS} widgets in 1 to #{Displays::Widgets::MAX_COLUMNS} columns, drawn " \
                         "black and white at each screen's size. Putting it again replaces it whole: that is how a stat or a " \
                         "list changes. The board is stamped with this request's clearance, and can go only on screens at " \
                         "or above it. Making a board shows it nowhere: display.rotation.add puts it in a screen's rotation. " \
                         "Use display.preview with the same widgets to see it first. Returns { board: #{BOARD_JSON} }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "name" => { "type" => "string", "description" => "lowercase letters, digits and hyphens: how rotations name it (trip-packing)" },
            **LAYOUT,
            "stale_after" => { "type" => "integer", "minimum" => 60, "maximum" => 86_400,
                               "description" => "Seconds a drawing stays good before live widgets are read again (default 600)" }
          },
          "required" => %w[name widgets],
          "additionalProperties" => false
        }
      }.freeze

      def call
        board = Displays.put_board!(name: arguments["name"], author: request.principal, clearance: request.realm,
                                    config: layout, stale_after: arguments["stale_after"])
        { "board" => board_json(board) }
      end
    end
  end
end
