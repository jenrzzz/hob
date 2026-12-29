module Admin
  # The boards screens rotate through (DISPLAY.md, "Boards and rotations"),
  # for a person: each one as every screen that could show it draws it,
  # what it is made of, and the form that makes or changes one.
  class DisplayBoardsController < BaseController
    rescue_from Displays::Error, JSON::ParserError, ArgumentError, TypeError do |e|
      redirect_back_or_to admin_display_boards_path, alert: e.message
    end

    def index
      screens = Displays::Report.screens
      @boards = DisplayBoard.includes(:owner).order(:name).map { |board| Displays::Report.board(board, screens: screens) }
      @realms = Realm.order(:rank).pluck(:slug).select { |realm| Display.rank(realm) <= Display.rank(Current.clearance) }
    end

    def show
      @board = DisplayBoard.find_by(name: params[:name]) or return redirect_to(admin_display_boards_path, alert: "No board #{params[:name]}.")
      @report = Displays::Report.board(@board)
      @realms = Realm.order(:rank).pluck(:slug).select { |realm| Display.rank(realm) <= Display.rank(Current.clearance) }
    end

    # Made, or changed, by name. The config is JSON text.
    def save
      config = params[:config].presence && JSON.parse(params[:config])
      raise ArgumentError, "config must be a JSON object" unless config.nil? || config.is_a?(Hash)

      board = Displays.define_board!(name: params[:name].to_s.strip, by: current_person, clearance: Current.clearance, kind: params[:kind].presence,
                                     realm: params[:realm].presence, config: config, stale_after: params[:stale_after].presence)
      redirect_to admin_display_board_path(board.name), notice: "Saved #{board.name}."
    end

    def delete
      board = DisplayBoard.find_by(name: params[:name]) or raise Displays::NotFound, "No board #{params[:name]}."
      was_in = Displays.rotations_with(board)
      Displays.delete_board!(board, by: current_person)
      redirect_to admin_display_boards_path, notice: "Deleted #{board.name}#{" and took it out of #{was_in.to_sentence}'s rotation" if was_in.any?}."
    end
  end
end
