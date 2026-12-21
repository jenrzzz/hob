require "test_helper"

# DISPLAY.md, "The weather board": the NWS office's latest forecast
# discussion, rewritten for a screen when it is newer than the board.
class WeatherDiscussionTest < ActiveSupport::TestCase
  LISTING = { "@graph" => [
    { "id" => "older-id", "issuanceTime" => "2026-12-20T11:00:00+00:00" },
    { "id" => "afd-id", "issuanceTime" => "2026-12-21T11:12:00+00:00" }
  ] }.freeze
  PRODUCT = { "id" => "afd-id", "issuanceTime" => "2026-12-21T11:12:00+00:00",
              "productText" => "AREA FORECAST DISCUSSION\nNATIONAL WEATHER SERVICE SAN FRANCISCO CA\n.SYNOPSIS...A cold high." }.freeze
  SUMMARY = { "big_picture" => "A cold high settles in after **Sunday**'s front.",
              "next_days" => [ "Tue-Thu: near-record lows inland", "" ],
              "beyond" => "A front arrives **Christmas Eve**." }.freeze

  setup do
    ENV["HOB_WEATHER_BOARD"] = "weather-pattern"
    ENV["HOB_TIME_ZONE"] = "America/Los_Angeles"
    @requests = []
    Web.resolver = ->(_host) { [ "93.184.216.34" ] }
    Web.transport = lambda do |_verb, uri, _address, _body, headers|
      @requests << [ uri.to_s, headers["Accept"] ]
      answer = uri.path.start_with?("/products/types/") ? LISTING : PRODUCT
      [ 200, answer.to_json, { "content-type" => "application/ld+json" } ]
    end
    @board = board!("weather-pattern", kind: "widgets", realm: "personal",
                    config: { "title" => "Bay Area pattern", "columns" => 2,
                              "widgets" => [ { "type" => "text", "markdown" => "old" } ] })
    @board.update_columns(updated_at: Time.utc(2026, 12, 19))
  end

  teardown do
    Web.transport = nil
    Web.resolver = nil
    %w[HOB_WEATHER_BOARD HOB_WEATHER_OFFICE HOB_TIME_ZONE].each { |key| ENV.delete(key) }
  end

  test "a newer discussion is summarized onto the board, as its owner, keeping its title and realm" do
    @fake.reply(SUMMARY.to_json)

    assert_equal :written, WeatherDiscussion.refresh!

    assert_equal [ [ "https://api.weather.gov/products/types/AFD/locations/MTR", "application/ld+json" ],
                   [ "https://api.weather.gov/products/afd-id", "application/ld+json" ] ], @requests
    assert_includes @fake.calls.last.messages.last["content"].to_s, "A cold high."
    refute_match(/"(min|max)Items"/, @fake.calls.last.schema.to_json, "Anthropic structured output refuses maxItems")
    assert_equal "weather.discussion", UsageEvent.find_by(role: "weather-writer").operation

    board = @board.reload
    assert_equal [ "Bay Area pattern", 2, "personal", @principal.id ],
                 [ board.config["title"], board.config["columns"], board.realm, board.owner_id ]
    big, days, beyond = board.config["widgets"]
    assert_equal "A cold high settles in after **Sunday**'s front.", big["markdown"]
    assert_equal [ "Tue-Thu: near-record lows inland" ], days["items"], "blank items are dropped"
    assert_equal "A front arrives **Christmas Eve**.\n\n*AFD MTR, issued Mon 3:12 AM*", beyond["markdown"]
  end

  test "a board written since the last issuance is left alone and costs no model call" do
    @board.update_columns(updated_at: Time.utc(2026, 12, 21, 12))

    assert_equal :current, WeatherDiscussion.refresh!
    assert_empty @fake.calls
    assert_equal "old", @board.reload.config["widgets"].first["markdown"]

    @fake.reply(SUMMARY.to_json)
    assert_equal :written, WeatherDiscussion.refresh!(force: true)
  end

  test "quiet without HOB_WEATHER_BOARD or the board, and a bad office is refused before any request" do
    ENV.delete("HOB_WEATHER_BOARD")
    assert_equal :not_configured, WeatherDiscussion.refresh!

    ENV["HOB_WEATHER_BOARD"] = "no-such-board"
    assert_equal :no_board, WeatherDiscussion.refresh!

    ENV["HOB_WEATHER_BOARD"] = "weather-pattern"
    ENV["HOB_WEATHER_OFFICE"] = "../x"
    assert_raises(WeatherDiscussion::Error) { WeatherDiscussion.refresh! }
    assert_empty @requests
  end

  test "the job logs a failed fetch instead of raising" do
    Web.transport = ->(*) { [ 503, "down", { "content-type" => "text/plain" } ] }

    assert_equal :failed, WeatherDiscussionJob.perform_now
    assert_equal "old", Clearance.with("intimate") { @board.reload.config["widgets"].first["markdown"] }
  end
end
