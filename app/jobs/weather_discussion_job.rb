# The weather board (DISPLAY.md, "The weather board"), from config/recurring.yml
# every 30 minutes and from a Miniflux webhook. WeatherDiscussion.refresh!
# looks first and writes only when the NWS office has issued a discussion
# since the board was last written, so most runs cost one small request.
class WeatherDiscussionJob < ApplicationJob
  queue_as :default
  # Two triggers for one issuance (the clock and the webhook) must not both
  # pay for a summary; the second finds the board current.
  limits_concurrency to: 1, key: "weather-discussion", duration: 5.minutes

  def perform(force: false)
    Clearance.with(Displays.top_realm) do
      outcome = WeatherDiscussion.refresh!(force: force)
      Rails.logger.info("weather discussion: #{outcome}") unless outcome == :current
      outcome
    end
  rescue WeatherDiscussion::Error, Gateway::Error => e
    Rails.logger.warn("weather discussion: #{e.class}: #{e.message}")
    :failed
  end
end
