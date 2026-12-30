module Admin
  # The household's displays (DISPLAY.md, "People: admin and API"), as a
  # person manages them here: what each is showing, its rotation slot by
  # slot, the posts on it, a board brought up for a while, and who can see
  # it. The last is told to whoever reads what an agent would release onto
  # it (SENTINEL.md, "Releases"). Adoption, reset and revoking are still
  # rake tasks.
  class DisplaysController < BaseController
    SHOW_MINUTES = [ 5, 10, 30, 60, 120 ].freeze

    before_action :find, except: :index
    before_action :open!, only: %i[frame rotation advance put_up clear_post configure]
    helper_method :span, :window_words, :clock_time

    rescue_from Displays::Error, ActiveRecord::RecordInvalid, ArgumentError, TypeError do |e|
      redirect_to (@display ? admin_display_path(@display) : admin_displays_path), alert: e.message
    end

    def index
      reach = Displays::Report.reach
      @displays = Display.live.order(:name).map { |display| Displays::Report.display(display, clearance: Current.clearance, reach: reach) }
    end

    def show
      @report = Displays::Report.display(@display, clearance: Current.clearance, detail: true)
    end

    # What it shows now, or one of its boards (?board=<name>), upright, as a PNG.
    def frame
      source = nil
      if params[:board].present?
        board = Clearance.with(@display.realm) { DisplayBoard.find_by(name: params[:board].to_s) } or return head(:not_found)
        source = "board:#{board.id}"
      end
      frame = Displays.frame!(@display, source: source)
      response.headers["Cache-Control"] = "private, no-cache"
      return unless stale?(etag: [ frame.digest, @display.rotate ], template: false)

      send_data Displays::Png.upright(frame.bytes, rotate: @display.rotate), type: "image/png", disposition: "inline"
    rescue Displays::Error, Calendars::Error, Todos::Error => e
      render plain: e.message, status: :service_unavailable
    end

    def update
      Displays.set_audience!(@display, params[:audience])
      redirect_back_or_to admin_displays_path, notice: "#{@display.label}: #{@display.config['audience'].presence || 'no audience said'}."
    end

    # The way it hangs, its inks, and the longest it sleeps.
    def configure
      Displays.configure!(@display, rotate: params[:rotate].presence, palette: params[:palette].presence,
                                    max_sleep: params[:max_sleep_minutes].present? ? (Float(params[:max_sleep_minutes]) * 60).round : nil)
      redirect_to admin_display_path(@display), notice: "#{@display.label}: turned #{@display.rotate}°, drawn in #{Displays::PALETTE_NAMES[@display.palette]}, " \
                                                        "sleeps at most #{span(@display.max_sleep)}. It changes at its next wake."
    end

    # One change to the rotation: `op` is add, change, remove, up or down.
    # All but add name a slot by its place and its board, so a rotation that
    # changed since the page was drawn is not changed blind.
    def rotation
      slots = @display.rotation.map(&:dup)
      if params[:op] == "add"
        slots << timed("board" => params[:board].to_s)
      else
        at = Integer(params[:index])
        slot = slots[at]
        raise Displays::Invalid, "The rotation changed since this page was drawn. Look again." unless slot && slot["board"] == params[:board]

        case params[:op]
        when "change" then slots[at] = timed(slot.slice("board", "until", "by"))
        when "remove" then slots.delete_at(at)
        when "up" then slots.insert([ at - 1, 0 ].max, slots.delete_at(at))
        when "down" then slots.insert([ at + 1, slots.size - 1 ].min, slots.delete_at(at))
        else raise Displays::Invalid, "unknown change #{params[:op].inspect}"
        end
      end
      Displays.set_rotation!(@display, slots)
      redirect_to admin_display_path(@display), notice: "#{@display.label}'s rotation: #{slots.map { |s| s['board'] }.join(', ').presence || 'empty, so the clock'}."
    end

    def advance
      Clearance.with(@display.realm) { Displays.advance!(@display) } or
        raise Displays::Invalid, "#{@display.label} is not in its rotation now, so there is no next board."
      redirect_to admin_display_path(@display), notice: "The next board goes up at #{@display.label}'s next wake, by #{clock_time(Displays.next_wake_at(@display))}."
    end

    def put_up
      board = DisplayBoard.find_by(name: params[:board].to_s) or raise Displays::NotFound, "no board #{params[:board]}"
      minutes = Integer(params[:minutes].presence || SHOW_MINUTES.second)
      Displays.show_board!(@display, board, by: current_person, ttl: minutes * 60)
      redirect_to admin_display_path(@display), notice: "#{board.name} goes up at #{@display.label}'s next wake, by #{clock_time(Displays.next_wake_at(@display))}, for #{span(minutes * 60)}."
    end

    def clear_post
      post = @display.posts.live.find_by(id: params[:post_id]) or raise Displays::NotFound, "That post is already down."
      post.clear!
      redirect_to admin_display_path(@display), notice: "Took down #{post.title}."
    end

    private

    def find
      @display = Display.find(params[:id])
    end

    def open!
      return if Displays.open_to?(@display, Current.clearance)

      raise Displays::Forbidden, "#{@display.label} is a #{@display.realm} display, above your clearance."
    end

    # A slot's time, from the form: minutes up each turn, and the window of the week it is in.
    def timed(slot)
      window = { "days" => Array(params[:days]).map(&:to_s) & Displays::Rotation::DAYS, "from" => params[:from].presence, "to" => params[:to].presence }
      window = window.compact.reject { |_, value| value.empty? }
      slot.merge("seconds" => (Float(params[:minutes].presence || 5) * 60).round).merge(window.any? ? { "when" => window } : {})
    end

    def span(seconds)
      seconds = seconds.to_i
      return "#{seconds} s" if seconds < 60
      return "#{(seconds / 60.0).round(1).to_s.delete_suffix('.0')} min" if seconds < 3600

      "#{(seconds / 3600.0).round(1).to_s.delete_suffix('.0')} h"
    end

    def window_words(window)
      return "always" if window.blank?

      week = Displays::Rotation::DAYS.rotate(1)
      days = week & Array(window["days"])
      named = case days
      when [] then nil
      when week then "every day"
      when week.first(5) then "weekdays"
      when week.last(2) then "weekends"
      else days.join(" ")
      end
      [ named, (window["from"] && "#{window['from']}–#{window['to']}") ].compact.join(", ")
    end

    def clock_time(time)
      Time.zone.parse(time.to_s).in_time_zone(Displays.zone).strftime("%-H:%M")
    end
  end
end
