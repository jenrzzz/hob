module Admin
  # The household's displays (DISPLAY.md), as far as a person manages them
  # here: where each is, what it may show, and who can see it. The last is
  # told to whoever reads what an agent would release onto it (SENTINEL.md,
  # "Releases"). Adoption, rotations and boards are still rake tasks.
  class DisplaysController < BaseController
    def index
      @displays = Display.live.order(:name)
      @reach = SentinelPolicy.where.not(release: {}).includes(:principal).to_a
    end

    def update
      display = Display.find(params[:id])
      Displays.set_audience!(display, params[:audience])
      redirect_to admin_displays_path, notice: "#{display.label}: #{display.config['audience'].presence || 'no audience said'}."
    rescue Displays::Error, ActiveRecord::RecordInvalid => e
      redirect_to admin_displays_path, alert: e.message
    end
  end
end
