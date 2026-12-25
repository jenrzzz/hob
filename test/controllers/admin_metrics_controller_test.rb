require "test_helper"

# What the household counts, from the admin pages (METRICS.md): every
# metric with how it stands, and one metric's periods and points.
class AdminMetricsControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 12, 16, 12)
    admin_signing_in!
    @muse, = agent("muse")
    Metrics.define({ "name" => "groceries", "title" => "Grocery spending", "unit" => "USD", "better" => "lower", "target" => 200,
                     "measure" => "Every grocery transaction in the budget", "realm" => "household" }, owner: @principal)
    writer = Metrics::Writer.new(principal: @muse, surface: "muse")
    points = [ [ 150, "2026-11-30" ], [ 1210.5, "2026-12-07" ], [ 40, "2026-12-15" ] ].map { |value, at| { "value" => value, "at" => at } }
    Metrics.record({ "metric" => "groceries", "points" => points }, by: writer)
    Metrics.record({ "metric" => "groceries", "value" => 12, "at" => "2026-12-16", "note" => "Co-op <milk>" }, by: writer)
  end

  teardown { admin_signed_out! }

  test "nobody sees the metrics without signing in" do
    get "/admin/metrics"
    assert_redirected_to "/login"
  end

  test "the index says how each metric stands, and draws its last periods" do
    Metrics.define({ "name" => "old", "title" => "An old count", "unit" => "times", "better" => "higher", "measure" => "x",
                     "realm" => "household", "retired" => true }, owner: @principal)
    admin_sign_in
    get "/admin/metrics"
    assert_response :ok
    assert_select "nav a.current", "Metrics"
    assert_select "tr", /Grocery spending.*USD, summed by the week.*≤ 200.*52.*1,210\.5.*off target.*worse/m
    assert_select "tr svg.metric-chart polyline", 1
    assert_select "tr svg.metric-chart line.target", 1
    assert_select "tr", /An old count.*retired/m
  end

  test "a metric's page shows its periods, newest first, and who reported each point" do
    admin_sign_in
    get "/admin/metrics/groceries"
    assert_response :ok
    assert_select "h1", /Grocery spending/
    assert_select "dl.facts", /target ≤ 200 USD a week/
    assert_select "table" do
      assert_select "tr", /2026-12-14.*2026-12-20.*52.*so far.*on target/m
      assert_select "tr", /2026-12-07.*1,210\.5.*off target/m
    end
    assert_select "td", /Co-op <milk>/
    assert_includes response.body, "Co-op &lt;milk&gt;", "a note is a reporter's words, shown as text"
    assert_select "td", "muse via muse"

    get "/admin/metrics/nothing"
    assert_response :not_found
  end

  test "an empty house says how to start" do
    Metric.destroy_all
    admin_sign_in
    get "/admin/metrics"
    assert_select "p.muted", /Nothing is counted yet/
  end
end
