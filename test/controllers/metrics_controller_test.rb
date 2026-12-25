require "test_helper"

# /v1/metrics (METRICS.md): a person's own app defines and reports. The
# companion app sends Apple Health through it.
class MetricsControllerTest < ActionDispatch::IntegrationTest
  WEIGHT = { name: "jenner-weight", title: "Weight", unit: "lb", measure: "The day's average in Apple Health",
             aggregate: "mean", period: "week", better: "near", target: 150, tolerance: 2, realm: "personal" }.freeze

  setup { travel_to Time.utc(2026, 12, 16, 12) }

  def phone(clearance = "intimate")
    { "Authorization" => "Bearer #{ApiKey.issue!(principal: @principal, surface: "app:Test iPhone", default_clearance: clearance)}" }
  end

  def report(points, metric: "jenner-weight", headers: phone)
    post "/v1/metrics/points", params: { metric: metric, points: points }, headers: headers, as: :json
  end

  test "a person's app defines a metric, reports days, and reads how it stands" do
    post "/v1/metrics", params: WEIGHT, headers: phone, as: :json
    assert_response :created
    assert_equal @principal.name, body.dig("metric", "whose")

    days = [ { value: 151.2, at: "2026-12-14", source: "Apple Health" }, { value: 150.4, at: "2026-12-15", source: "Apple Health" } ]
    report(days)
    assert_response :ok
    assert_equal [ 2, 0 ], body.values_at("changed", "unchanged")
    assert_equal({ "principal" => @principal.name, "surface" => "app:Test iPhone" }, body["points"].first["written_by"])

    report(days)
    assert_equal [ 0, 2 ], body.values_at("changed", "unchanged"), "sending the same days again is nothing"

    get "/v1/metrics", headers: phone
    assert_response :ok
    assert_equal 150.4, body["metrics"].sole.dig("latest", "value")
    assert_equal @principal.name, body["principal"]
    assert_equal Metrics.zone.tzinfo.name, body["time_zone"]
    assert_equal %w[household personal intimate], body["realms"]
  end

  test "defining again changes it, and a retired one is listed only when asked for" do
    2.times { post "/v1/metrics", params: WEIGHT, headers: phone, as: :json }
    assert_response :ok
    post "/v1/metrics", params: { name: "jenner-weight", retired: true }, headers: phone, as: :json
    assert_response :ok

    get "/v1/metrics", headers: phone
    assert_empty body["metrics"]
    get "/v1/metrics?retired=true", headers: phone
    assert_equal "jenner-weight", body["metrics"].sole["name"]
    report([ { value: 1, at: "2026-12-14" } ])
    assert_response :unprocessable_entity
    assert_match(/retired/, body["error"])
  end

  test "a key cleared below a metric's realm neither sees it nor reports to it, nor defines above itself" do
    post "/v1/metrics", params: WEIGHT, headers: phone, as: :json
    get "/v1/metrics", headers: phone("household")
    assert_empty body["metrics"]
    assert_equal %w[household], body["realms"]
    report([ { value: 1, at: "2026-12-14" } ], headers: phone("household"))
    assert_response :not_found
    post "/v1/metrics", params: WEIGHT.merge(name: "jenner-sleep"), headers: phone("household"), as: :json
    assert_response :unprocessable_entity
  end

  test "what will not do is 422 with the reason, and a batch is all or nothing" do
    post "/v1/metrics", params: WEIGHT, headers: phone, as: :json
    report([ { value: 150, at: "2026-12-14" }, { value: 150, at: "2026-12-20" } ])
    assert_response :unprocessable_entity
    assert_match(/points\[1\]: at is in the future/, body["error"])
    assert_equal 0, MetricPoint.count

    post "/v1/metrics/points", params: { metric: "jenner-weight", value: 150 }, headers: phone, as: :json
    assert_response :unprocessable_entity
    post "/v1/metrics", params: WEIGHT.merge(name: "x", colour: "red"), headers: phone, as: :json
    assert_match(/unknown attribute: colour/, body["error"])
  end

  test "an agent has no way in" do
    _agent, token = agent
    get "/v1/metrics", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    report([ { value: 1, at: "2026-12-14" } ], headers: { "Authorization" => "Bearer #{token}" })
    assert_response :forbidden
  end

  test "readings stay out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "metric" => "w", "points" => "[FILTERED]" }, filter.filter("metric" => "w", "points" => [ { "value" => 150 } ]))
  end
end
