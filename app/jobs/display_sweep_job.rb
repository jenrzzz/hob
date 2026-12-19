# Every minute (DISPLAY.md, "Frames: limner"): for each screen, draw what it
# shows now and what comes next, ahead of the wake that asks, so no device
# waits on limner. A frame whose source is gone (an expired post, a board
# out of the rotation) is dropped after a day.
class DisplaySweepJob < ApplicationJob
  queue_as :default

  def perform
    Clearance.with(Displays.top_realm) do
      Current.set(surface: "displays") { Displays.sweep! }
    end
  end
end
