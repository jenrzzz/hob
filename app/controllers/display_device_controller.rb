# What the routes a display calls share (DISPLAY.md, "Devices"). A device
# cannot send a bearer key, so it has none: its token, in the path or in a
# TRMNL's Access-Token header, is the whole of the secret and opens exactly
# one display. The display is found at the top clearance and everything
# after runs at the display's own realm, the way a cast's feed does.
class DisplayDeviceController < ApplicationController
  skip_before_action :authenticate!, :gate_agents!
  skip_around_action :with_clearance

  private

  def as_display(token)
    Displays.as_device(token) do |display|
      return render(json: { error: "not found" }, status: :not_found) if display.nil?

      @display = display
      yield
    end
  end

  def public_base
    ENV["HOB_CLIENT_URL"].presence&.chomp("/") || request.base_url
  end

  def frame_url(frame)
    name = frame ? "#{frame.hex}.#{frame.extension}" : "blank.#{@display.frame_format}"
    "#{public_base}/displays/#{@display.token}/frames/#{name}"
  end
end
