module Sentinel
  module Native
    # display.boards: what could go in a rotation.
    class DisplayBoards < DisplayHandler
      CAPABILITY = {
        "name" => "display.boards",
        "description" => "List the boards that screens rotate through, at or below this request's clearance: people's " \
                         "(calendars, todos, Grafana panels) and agents' widget boards, with the screens whose rotation each " \
                         "is in. `yours` marks boards you made, which you may change with display.board.put. Returns " \
                         "{ boards: [#{BOARD_JSON} plus yours] }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => { "mine" => { "type" => "boolean", "description" => "Only boards you made" } },
          "additionalProperties" => false
        }
      }.freeze

      def call
        boards = DisplayBoard.includes(:owner).order(:name)
        boards = boards.where(owner: request.principal) if arguments["mine"]
        { "boards" => boards.map { |board| board_json(board).merge("yours" => board.owned_by?(request.principal)) } }
      end
    end
  end
end
