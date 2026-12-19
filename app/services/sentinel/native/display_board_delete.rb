module Sentinel
  module Native
    # display.board.delete: a board gone, and out of every rotation.
    class DisplayBoardDelete < DisplayHandler
      CAPABILITY = {
        "name" => "display.board.delete",
        "description" => "Delete a board you made. It leaves every rotation it was in. Returns { deleted: #{BOARD_JSON} }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => { "name" => { "type" => "string" } },
          "required" => %w[name],
          "additionalProperties" => false
        }
      }.freeze

      def call
        board = board!(arguments["name"])
        json = board_json(board)
        Displays.delete_board!(board, by: request.principal)
        { "deleted" => json }
      end
    end
  end
end
