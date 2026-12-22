# A TRMNL whose firmware was pointed at hob ("bring your own server";
# DISPLAY.md, "TRMNL: hob is its server"). Three calls, at the paths the
# firmware knows:
#
# GET  /api/setup     ID: <MAC>                     → { api_key, friendly_id, image_url, message }
# GET  /api/display   Access-Token, and what it is  → { image_url, filename, refresh_rate, ... }
# POST /api/log       Access-Token, its own errors  → 204
#
# A MAC is no secret, so setup hands out a token only while the display is
# pending, and each call re-issues the token and the code on its screen:
# whoever asked last holds the only working token, and a person adopts the
# display by the code they can see on the device in front of them. If that
# code does not match, someone else asked after the device did, and
# adoption fails safe. Once adopted, setup answers 404 until a person resets
# the display.
#
# A double-click on the device's button means "next board". The firmware runs
# whatever special function the last answer named, by sending a
# `special_function` header on its next call, and draws the answer only if
# `action` names that same function. guest_mode is the one that both draws
# the image it is given and keeps to refresh_rate; hob means nothing else by it.
class TrmnlController < DisplayDeviceController
  DOUBLE_CLICK = "guest_mode".freeze

  MAC = /\A[0-9A-F]{2}(:[0-9A-F]{2}){5}\z/

  def setup
    mac = request.headers["ID"].to_s.upcase
    return render(json: { status: 404, message: "ID must be the device's MAC address" }, status: :bad_request) unless mac.match?(MAC)

    display = Clearance.with(Displays.top_realm) do
      found = Display.find_by(mac: mac)
      next nil if found && !found.pending?

      found ||= Display.new(mac: mac, model: "trmnl_og")
      found.assign_attributes(token: Display.new_token, friendly_id: Display.new_friendly_id)
      found.save!
      found
    end
    return render(json: { status: 404, message: "This device is already set up in hob. Reset it there to set it up again." }, status: :not_found) unless display

    DisplayRenderJob.perform_later(display.id, "setup")
    @display = display
    render json: { status: 200, api_key: display.token, friendly_id: display.friendly_id,
                   image_url: frame_url(nil), message: "Adopt #{display.friendly_id} in hob" }
  end

  def current
    as_display(request.headers["Access-Token"]) do
      next render(json: { status: 500, reset_firmware: true, image_url: frame_url(nil), filename: "revoked", refresh_rate: 3600 }) if @display.revoked?

      @display.seen!(battery_mv: millivolts(request.headers["Battery-Voltage"]), rssi: integer(request.headers["RSSI"]),
                     firmware: request.headers["FW-Version"].to_s.first(40))
      # The header is `special_function`; Rails finds it only by its dashed name.
      double_click = request.headers["Special-Function"].present?
      Displays.advance!(@display) if double_click
      wake = Displays.wake(@display)
      answer = { status: 0, image_url: frame_url(wake.frame), filename: wake.frame&.hex || "blank",
                 refresh_rate: wake.sleep, reset_firmware: false, update_firmware: false, firmware_url: nil,
                 special_function: DOUBLE_CLICK }
      answer[:action] = DOUBLE_CLICK if double_click
      render json: answer
    end
  end

  def log
    as_display(request.headers["Access-Token"]) do
      entries = params.to_unsafe_h.except("controller", "action", "format")
      @display.record_log!([ JSON.generate(entries).first(4_000) ])
      head :no_content
    end
  end

  private

  def millivolts(value)
    volts = Float(value.to_s, exception: false) or return nil
    (volts * 1000).round
  end

  def integer(value)
    Integer(value.to_s, exception: false)
  end
end
