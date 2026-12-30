module V1
  # The household's displays (DISPLAY.md, "People: admin and API"), for a
  # person's key: what each is showing, its rotation, its live posts, and who
  # can see it. What is on a display is told, and changed, only by a key at
  # or above the display's realm.
  #
  # GET    /v1/displays                 → [display]
  # GET    /v1/displays/:id             → display, with rotation, posts and boards
  # PATCH  /v1/displays/:id             { audience?, rotate?, palette?, max_sleep? }   only what is given changes.
  #                                     audience: who can see it, blank clears it. rotate: 0, 90, 180 or 270, the way it
  #                                     hangs. palette: one of its `palettes`. max_sleep: seconds, the longest it sleeps.
  # GET    /v1/displays/:id/frame       → image/png: what it shows now, upright. ?board=<name>: that board, drawn for this screen
  # PUT    /v1/displays/:id/rotation    { rotation: [{ board, seconds, when?: { days?, from?, to? }, until?, by? }] }   the whole of it, in order
  # POST   /v1/displays/:id/next        the rotation moves on to its next board (at the next wake)
  # POST   /v1/displays/:id/show        { board, ttl? }   that board, up for ttl seconds instead of the rotation
  # DELETE /v1/displays/:id/posts/:post_id   a live post taken down
  #
  # display: { id, name, model, roles, realm, status, owner, audience?, released_to_by: [{ grant, agent, capability }],
  #            width, height, rotate, palette?, palettes?, max_sleep, last_seen_at?, battery_mv?, rssi?, firmware?, next_wake_at?, open,
  #            showing?: { title, source, kind, board?, post?, remaining, rotates, frame? },
  #            rotation?: [{ board, seconds, when?, until?, by?, kind?, missing, open, on }],
  #            posts?: [post], boards?: [{ name, kind, realm, owner }] }
  # `open` is whether this key may see what is on it. Every change answers the display, in detail.
  class DisplaysController < ApplicationController
    before_action :require_trusted!
    before_action :find, except: :index

    rescue_from(Displays::Error) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(Displays::NotFound) { |e| render json: { error: e.message }, status: :not_found }
    rescue_from(Displays::Forbidden) { |e| render json: { error: e.message }, status: :forbidden }
    rescue_from(Displays::Unavailable) { |e| render json: { error: e.message }, status: :service_unavailable }

    def index
      reach = Displays::Report.reach
      render json: Display.live.order(:name).map { |display| Displays::Report.display(display, clearance: Current.clearance, reach: reach) }
    end

    def show
      detail
    end

    def update
      Displays.set_audience!(@display, params[:audience]) if params.key?(:audience)
      settings = params.permit(:rotate, :palette, :max_sleep).to_h.symbolize_keys
      if settings.any?
        open!
        Displays.configure!(@display, **settings)
      end
      detail
    end

    def frame
      open!
      source = nil
      if params[:board].present?
        board = Clearance.with(@display.realm) { DisplayBoard.find_by(name: params[:board].to_s) } or
          raise Displays::NotFound, "no board #{params[:board]} that #{@display.label} may show"
        source = "board:#{board.id}"
      end
      frame = Displays.frame!(@display, source: source)
      response.headers["Cache-Control"] = "private, no-cache"
      return unless stale?(etag: [ frame.digest, @display.rotate ], template: false)

      send_data Displays::Png.upright(frame.bytes, rotate: @display.rotate), type: "image/png", disposition: "inline"
    end

    def rotation
      open!
      slots = Array(params[:rotation]).map { |slot| slot.to_unsafe_h.slice("board", "seconds", "when", "until", "by").compact }
      Displays.set_rotation!(@display, slots)
      detail
    end

    def advance
      open!
      Clearance.with(@display.realm) { Displays.advance!(@display) } or
        raise Displays::Invalid, "#{@display.label} is not in its rotation now, so there is no next board"
      detail
    end

    def put_up
      open!
      board = DisplayBoard.find_by(name: params[:board].to_s) or raise Displays::NotFound, "no board #{params[:board]}"
      Displays.show_board!(@display, board, by: Current.principal, ttl: params[:ttl])
      detail
    end

    def clear_post
      open!
      post = @display.posts.live.find_by(id: params[:post_id]) or raise Displays::NotFound, "no live post #{params[:post_id]} on #{@display.label}"
      post.clear!
      detail
    end

    private

    def find
      @display = Display.find(params[:id])
    end

    def open!
      return if Displays.open_to?(@display, Current.clearance)

      raise Displays::Forbidden, "#{@display.label} is a #{@display.realm} display, and this key is at #{Current.clearance}"
    end

    def detail
      render json: Displays::Report.display(@display.reload, clearance: Current.clearance, detail: true)
    end
  end
end
