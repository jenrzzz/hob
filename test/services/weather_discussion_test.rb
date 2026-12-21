require "test_helper"

# DISPLAY.md, "The weather board": the point's forecast as numbers and
# charts, under the office's latest discussion, summarized only when the
# board does not already show it.
class WeatherDiscussionTest < ActiveSupport::TestCase
  LISTING = { "@graph" => [
    { "id" => "older-id", "issuanceTime" => "2026-12-20T11:00:00+00:00" },
    { "id" => "afd-id", "issuanceTime" => "2026-12-21T11:27:00+00:00" }
  ] }.freeze
  PRODUCT = { "id" => "afd-id", "issuanceTime" => "2026-12-21T11:27:00+00:00",
              "productText" => "AREA FORECAST DISCUSSION\nNATIONAL WEATHER SERVICE SAN FRANCISCO CA\n.SYNOPSIS...A cold high." }.freeze
  POINT = { "properties" => { "forecast" => "https://api.weather.gov/gridpoints/MTR/85,105/forecast" } }.freeze
  # Monday afternoon, then night and day through Wednesday.
  PERIODS = [
    [ "This Afternoon", "2026-12-21T12:00:00-08:00", true, 52, 20, "Showers Likely" ],
    [ "Tonight", "2026-12-21T18:00:00-08:00", false, 38, 10, "Mostly Clear" ],
    [ "Tuesday", "2026-12-22T06:00:00-08:00", true, 50, 0, "Sunny" ],
    [ "Tuesday Night", "2026-12-22T18:00:00-08:00", false, 35, nil, "Clear" ],
    [ "Wednesday", "2026-12-23T06:00:00-08:00", true, 49, 60, "Rain" ],
    [ "Wednesday Night", "2026-12-23T18:00:00-08:00", false, 44, 80, "Rain" ]
  ].map do |name, start, day, temp, rain, sky|
    { "name" => name, "startTime" => start, "isDaytime" => day, "temperature" => temp,
      "probabilityOfPrecipitation" => { "unitCode" => "wmoUnit:percent", "value" => rain }, "shortForecast" => sky }
  end.freeze
  SUMMARY = { "pattern" => "A cold high settles in after **Sunday**'s front.", "ahead" => "A front arrives **Christmas Eve**." }.freeze

  setup do
    ENV["HOB_WEATHER_BOARD"] = "weather-pattern"
    ENV["HOB_TIME_ZONE"] = "America/Los_Angeles"
    @requests = []
    @forecast_status = 200
    Web.resolver = ->(_host) { [ "93.184.216.34" ] }
    Web.transport = lambda do |_verb, uri, _address, _body, headers|
      @requests << uri.path
      status, answer = case uri.path
      when %r{\A/products/types/} then [ 200, LISTING ]
      when %r{\A/products/} then [ 200, PRODUCT ]
      when %r{\A/points/} then [ @forecast_status, POINT ]
      else [ 200, { "properties" => { "periods" => PERIODS } } ]
      end
      [ status, answer.to_json, { "content-type" => "application/geo+json" } ]
    end
    @board = board!("weather-pattern", kind: "widgets", realm: "personal",
                    config: { "title" => "Bay Area pattern", "columns" => 2,
                              "widgets" => [ { "type" => "text", "markdown" => "old" } ] })
  end

  teardown do
    Web.transport = nil
    Web.resolver = nil
    %w[HOB_WEATHER_BOARD HOB_WEATHER_OFFICE HOB_WEATHER_POINT HOB_TIME_ZONE].each { |key| ENV.delete(key) }
  end

  def widgets = @board.reload.config["widgets"]

  test "a new discussion: numbers, charts and the summarized pattern, as the board's owner, at its realm" do
    @fake.reply(SUMMARY.to_json)

    assert_equal :written, WeatherDiscussion.refresh!

    assert_equal [ "/products/types/AFD/locations/MTR", "/products/afd-id", "/points/37.7749,-122.4194",
                   "/gridpoints/MTR/85,105/forecast" ], @requests
    assert_includes @fake.calls.last.messages.last["content"].to_s, "A cold high."
    refute_match(/"(min|max)Items"/, @fake.calls.last.schema.to_json, "Anthropic structured output refuses maxItems")
    assert_equal "weather.discussion", UsageEvent.find_by(role: "weather-writer").operation

    board = @board.reload
    assert_equal [ "Bay Area pattern", 3, "personal", @principal.id ],
                 [ board.config["title"], board.config["columns"], board.realm, board.owner_id ]
    now, rain, wet, temps, bars, pattern = widgets
    assert_equal [ "This Afternoon", "52", "Showers Likely" ], now.values_at("label", "value", "note")
    assert_equal [ "20", "through Tonight" ], rain.values_at("value", "note")
    assert_equal [ "Wed", "60%, Wednesday" ], wet.values_at("value", "note")
    assert_equal %w[Mon Tue Wed], temps["labels"]
    assert_equal [ [ 52, 50, 49 ], [ 38, 35, 44 ] ], temps["series"].map { |s| s["values"] }
    assert_equal [ [ 20, 0, 80 ] ], bars["series"].map { |s| s["values"] }, "a day's rain chance is its wettest period's"
    assert_equal "Pattern · AFD MTR, Mon 3:27 AM", pattern["title"]
    assert_equal "A cold high settles in after **Sunday**'s front. **Ahead:** A front arrives **Christmas Eve**.", pattern["markdown"]
  end

  test "the same discussion costs no model call: nothing within the hour, the numbers after it" do
    @fake.reply(SUMMARY.to_json)
    WeatherDiscussion.refresh!
    @requests.clear

    assert_equal :current, WeatherDiscussion.refresh!
    assert_equal [ "/products/types/AFD/locations/MTR" ], @requests

    @board.update_columns(updated_at: 2.hours.ago)
    assert_equal :forecast, WeatherDiscussion.refresh!
    assert_equal 1, @fake.calls.size
    assert_equal "Pattern · AFD MTR, Mon 3:27 AM", widgets.last["title"]

    @fake.reply(SUMMARY.merge("pattern" => "Forced.").to_json)
    assert_equal :written, WeatherDiscussion.refresh!(force: true)
    assert_match(/\AForced\./, widgets.last["markdown"])
  end

  test "without a forecast a new discussion goes up alone; an old one waits for it" do
    @forecast_status = 503
    @fake.reply(SUMMARY.to_json)

    assert_equal :written, WeatherDiscussion.refresh!
    assert_equal [ "text" ], widgets.map { |w| w["type"] }

    @board.update_columns(updated_at: 2.hours.ago)
    assert_raises(WeatherDiscussion::Error) { WeatherDiscussion.refresh! }
  end

  test "quiet without HOB_WEATHER_BOARD or the board; a bad office or point is refused before any request" do
    ENV.delete("HOB_WEATHER_BOARD")
    assert_equal :not_configured, WeatherDiscussion.refresh!

    ENV["HOB_WEATHER_BOARD"] = "no-such-board"
    assert_equal :no_board, WeatherDiscussion.refresh!

    ENV["HOB_WEATHER_BOARD"] = "weather-pattern"
    ENV["HOB_WEATHER_OFFICE"] = "../x"
    assert_raises(WeatherDiscussion::Error) { WeatherDiscussion.refresh! }
    assert_empty @requests

    ENV.delete("HOB_WEATHER_OFFICE")
    ENV["HOB_WEATHER_POINT"] = "37.77/../x"
    assert_raises(WeatherDiscussion::Error) { WeatherDiscussion.point }
    ENV["HOB_WEATHER_POINT"] = " 37.123456, -122.5 "
    assert_equal "37.1235,-122.5", WeatherDiscussion.point
  end

  test "the job logs a failed fetch instead of raising" do
    Web.transport = ->(*) { [ 503, "down", { "content-type" => "text/plain" } ] }

    assert_equal :failed, WeatherDiscussionJob.perform_now
    assert_equal "old", Clearance.with("intimate") { widgets.first["markdown"] }
  end
end
