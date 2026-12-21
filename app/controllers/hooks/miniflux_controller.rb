# Miniflux's webhook (DISPLAY.md, "The weather board"): the feed reader
# POSTs here when it finds new entries, signed with the secret its webhook
# integration shows (X-Miniflux-Signature: hex HMAC-SHA256 of the body).
# A new entry on a forecast-discussion feed queues WeatherDiscussionJob;
# everything else is thanked and dropped. The signature is the only key:
# Miniflux sends no bearer, so this route has none.
#
# Which feeds count: HOB_WEATHER_MINIFLUX_FEEDS, Miniflux feed ids
# separated by commas, or, unset, any feed whose title or URL names an
# area forecast discussion.
module Hooks
  class MinifluxController < ApplicationController
    skip_before_action :authenticate!, :gate_agents!, :keep_dream_door
    skip_around_action :with_clearance

    DISCUSSION = /\bAFD\b|forecast discussion/i

    def create
      secret = ENV["MINIFLUX_WEBHOOK_SECRET"].to_s
      return head(:not_found) if secret.empty?

      body = request.raw_post
      return head(:unauthorized) unless signed?(body, secret)

      event = JSON.parse(body)
      return head(:no_content) unless event.is_a?(Hash) && event["event_type"] == "new_entries" && discussion?(event["feed"])

      WeatherDiscussionJob.perform_later
      head :accepted
    rescue JSON::ParserError
      head :bad_request
    end

    private

    def signed?(body, secret)
      given = request.headers["X-Miniflux-Signature"].to_s.strip.downcase
      expected = OpenSSL::HMAC.hexdigest("SHA256", secret, body)
      given.bytesize == expected.bytesize && ActiveSupport::SecurityUtils.secure_compare(expected, given)
    end

    def discussion?(feed)
      return false unless feed.is_a?(Hash)

      ids = ENV["HOB_WEATHER_MINIFLUX_FEEDS"].to_s.split(",").map(&:strip).reject(&:empty?)
      return ids.include?(feed["id"].to_s) if ids.any?

      [ feed["title"], feed["feed_url"] ].any? { |text| text.to_s.match?(DISCUSSION) }
    end
  end
end
