module V1
  # The boards screens rotate through (DISPLAY.md, "Boards and rotations"),
  # for a person's key: those at or below its clearance.
  #
  # GET    /v1/display_boards          → [board]
  # GET    /v1/display_boards/:name    → board
  # PUT    /v1/display_boards/:name    { kind?, realm?, config?, stale_after? }   made, or changed: what is left out stays
  # DELETE /v1/display_boards/:name    gone, and out of every rotation
  #
  # board: { id, name, kind, realm, owner, stale_after, config, in_rotations: [display names],
  #          screens: [{ id, name }], updated_at }
  # `config` comes without picture bytes (`bytes` says how many), and one put back without them keeps its pictures.
  # `screens` are those that could show it: GET /v1/displays/:id/frame?board=<name> draws it for one.
  class DisplayBoardsController < ApplicationController
    before_action :require_trusted!

    rescue_from(Displays::Error) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(Displays::NotFound) { |e| render json: { error: e.message }, status: :not_found }
    rescue_from(Displays::Forbidden) { |e| render json: { error: e.message }, status: :forbidden }

    def index
      screens = Displays::Report.screens
      render json: DisplayBoard.includes(:owner).order(:name).map { |board| Displays::Report.board(board, screens: screens) }
    end

    def show
      render json: Displays::Report.board(find)
    end

    def update
      board = Displays.define_board!(name: params[:name], by: Current.principal, clearance: Current.clearance, kind: params[:kind],
                                     realm: params[:realm], config: params[:config]&.to_unsafe_h, stale_after: params[:stale_after])
      render json: Displays::Report.board(board)
    end

    def destroy
      board = Displays.delete_board!(find, by: Current.principal)
      render json: { deleted: board.name }
    end

    private

    def find
      DisplayBoard.find_by(name: params[:name]) or raise Displays::NotFound, "no board #{params[:name]}"
    end
  end
end
