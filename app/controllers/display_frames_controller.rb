# A display's frame, by its digest (DISPLAY.md, "Devices"): what a TRMNL's
# image_url names. A digest names one picture forever, so it may be kept.
# `blank` is a white panel, for a wake that came before anything was drawn.
#
# GET /displays/:token/frames/:name.(bmp|png)
class DisplayFramesController < DisplayDeviceController
  def show
    as_display(params[:token]) do
      if params[:name] == "blank"
        next send_data(Displays::Png.blank(*@display.panel_size), type: "image/png", disposition: "inline") if @display.frame_format == "png"
        next send_data(Displays::Bmp.blank(*@display.panel_size), type: "image/bmp", disposition: "inline")
      end

      frame = @display.frames.find_by(digest: "sha256:#{params[:name]}") or next render(json: { error: "not found" }, status: :not_found)
      response.headers["Cache-Control"] = "private, max-age=86400, immutable"
      send_data frame.bytes, type: frame.media_type, disposition: "inline", filename: "#{frame.hex}.#{frame.extension}"
    end
  end
end
