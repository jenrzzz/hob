require "test_helper"

# Miniflux's webhook (DISPLAY.md, "The weather board"): signed by the shared
# secret, and only a new entry on a forecast-discussion feed queues a redraw.
class MinifluxHookTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SECRET = "shh-miniflux".freeze

  setup { ENV["MINIFLUX_WEBHOOK_SECRET"] = SECRET }

  teardown do
    ENV.delete("MINIFLUX_WEBHOOK_SECRET")
    ENV.delete("HOB_WEATHER_MINIFLUX_FEEDS")
  end

  def deliver(event, secret: SECRET)
    body = event.to_json
    post "/hooks/miniflux", params: body,
                            headers: { "Content-Type" => "application/json", "X-Miniflux-Event-Type" => event["event_type"].to_s,
                                       "X-Miniflux-Signature" => OpenSSL::HMAC.hexdigest("SHA256", secret, body) }
  end

  def new_entries(feed)
    { "event_type" => "new_entries", "feed" => feed, "entries" => [ { "id" => 1, "title" => "AFD MTR" } ] }
  end

  test "a new forecast discussion queues the weather board's redraw" do
    assert_enqueued_with(job: WeatherDiscussionJob) do
      deliver(new_entries({ "id" => 42, "title" => "NWS MTR Area Forecast Discussion", "feed_url" => "https://example.test/afd" }))
    end
    assert_response :accepted
  end

  test "other feeds and other events are dropped" do
    assert_no_enqueued_jobs do
      deliver(new_entries({ "id" => 7, "title" => "Some blog", "feed_url" => "https://blog.test/feed" }))
      assert_response :no_content
      deliver({ "event_type" => "save_entry", "entry" => { "feed" => { "title" => "AFD MTR" } } })
      assert_response :no_content
    end
  end

  test "HOB_WEATHER_MINIFLUX_FEEDS names the feeds by id instead" do
    ENV["HOB_WEATHER_MINIFLUX_FEEDS"] = "7, 9"
    assert_enqueued_with(job: WeatherDiscussionJob) { deliver(new_entries({ "id" => 9, "title" => "Weather" })) }
    assert_no_enqueued_jobs { deliver(new_entries({ "id" => 42, "title" => "AFD MTR" })) }
  end

  test "a wrong signature is refused, and without a secret the route is not there" do
    assert_no_enqueued_jobs { deliver(new_entries({ "id" => 1, "title" => "AFD MTR" }), secret: "guess") }
    assert_response :unauthorized

    ENV.delete("MINIFLUX_WEBHOOK_SECRET")
    deliver(new_entries({ "id" => 1, "title" => "AFD MTR" }))
    assert_response :not_found
  end
end
