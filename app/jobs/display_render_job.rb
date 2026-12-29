# One frame, drawn now (DISPLAY.md, "Frames: limner"): a post that just
# arrived, or a wake that found nothing drawn for what it should show. At
# the display's realm, as every device route runs.
class DisplayRenderJob < ApplicationJob
  queue_as :default
  discard_on Displays::NotFound

  def perform(display_id, source)
    display = Clearance.with(Displays.top_realm) { Display.find_by(id: display_id) } or return
    return if display.revoked? || display.browser? # a browser draws its own page (HOME.md)

    Clearance.with(display.realm) do
      Current.set(surface: "displays") { Displays::Render.ensure!(display, source) }
    end
  rescue Displays::Unavailable => e
    Rails.logger.warn("[displays] #{display&.label}: #{source}: #{e.message}")
  end
end
