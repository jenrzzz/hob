require "test_helper"

# Metrics (METRICS.md): what the household counts, how a period's points
# become one number, and which way that number is going.
class MetricsTest < ActiveSupport::TestCase
  WEDNESDAY = Time.utc(2026, 12, 16, 12)     # the week of Monday 2026-12-14
  GROCERIES = { "name" => "groceries", "title" => "Grocery spending", "unit" => "USD", "better" => "lower", "target" => 200,
                "measure" => "Every grocery transaction in the budget, the day it posted", "realm" => "household" }.freeze

  setup do
    travel_to WEDNESDAY
    @muse, = agent("muse")
    @writer = Metrics::Writer.new(principal: @muse, surface: "muse")
  end

  def define(attrs = {}, owner: @principal, **more)
    Metrics.define(GROCERIES.merge(attrs).merge(more.stringify_keys), owner: owner)
  end

  def record(value, at = nil, metric: "groceries", **more)
    Metrics.record({ "metric" => metric, "value" => value, "at" => at }.compact.merge(more.stringify_keys), by: @writer)
  end

  def invalid(pattern, &block)
    assert_match pattern, assert_raises(Metrics::Invalid, &block).message
  end

  test "a person defines a metric: summed by the week unless it says otherwise" do
    made = define
    assert made["created"]
    assert_equal [ "groceries", "USD", "sum", "week", "lower", 200.0, "tester", "household" ],
                 made["metric"].values_at("name", "unit", "aggregate", "period", "better", "target", "whose", "realm")
    assert_not made["metric"].key?("tolerance"), "tolerance is only said of a metric held near its target"

    invalid(/person's to define/) { define(name: "other", owner: @muse) }
    invalid(/needs unit and better/) { Metrics.define({ "name" => "x", "title" => "X", "measure" => "count it" }, owner: @principal) }
    invalid(/lowercase/) { define(name: "Not A Slug") }
    invalid(/Aggregate is one of/) { define(name: "odd", aggregate: "median") }
    invalid(/near what/) { define(name: "temp", better: "near", target: nil) }
    invalid(/unknown attribute: color/) { define(color: "red") }
    invalid(/unknown realm/) { define(name: "elsewhere", realm: "attic") }
  end

  test "defining a name again changes it, says what changed, and never moves its name or realm" do
    define
    changed = define(target: 180, period: "month")
    assert_equal [ false, %w[period target] ], [ changed["created"], changed["changed"].sort ]
    assert_equal [], Metrics.define({ "name" => "groceries", "target" => 180 }, owner: @principal)["changed"]
    invalid(/realm cannot be changed/) { define(realm: "personal") }
    assert_equal "tester", define(title: "Groceries")["metric"]["whose"]
    assert_equal 1, Metric.count
  end

  test "a metric cannot be made above the clearance it is asked for at" do
    Current.clearance = "household"
    invalid(/above this request's clearance/) { define(realm: "personal") }
  end

  test "a point is found by its instant: again is nothing, another value corrects it" do
    define
    first = record(84.12, "2026-12-14", note: "Co-op", source: "budget.transactions")
    assert_equal [ 1, 0 ], first.values_at("changed", "unchanged")
    assert_equal({ "at" => "2026-12-14T00:00:00Z", "value" => 84.12, "note" => "Co-op", "source" => "budget.transactions",
                   "written_by" => { "principal" => "muse", "surface" => "muse" } }, first["points"].sole)

    again = record(84.12, "2026-12-14")
    assert_equal [ 0, 1, "Co-op" ], [ again["changed"], again["unchanged"], again["points"].sole["note"] ]

    corrected = Metrics.record({ "metric" => "groceries", "value" => 48.12, "at" => "2026-12-14" },
                               by: Metrics::Writer.new(principal: @principal, surface: "claude-code"))
    assert_equal [ 1, 48.12, "tester" ], [ corrected["changed"], corrected["points"].sole["value"], corrected["points"].sole.dig("written_by", "principal") ]
    assert_equal 1, MetricPoint.count
  end

  test "a value with no time is now, and each is its own point" do
    define
    record(10)
    travel 1.second
    assert_equal 30.0, record(20)["this"]["value"]
    assert_equal [ WEDNESDAY, WEDNESDAY + 1 ], MetricPoint.order(:at).pluck(:at)
  end

  test "what will not do is refused, and a batch is all or nothing" do
    define
    invalid(/value is required/) { Metrics.record({ "metric" => "groceries" }, by: @writer) }
    invalid(/value is a number/) { record("about ten") }
    invalid(/in the future/) { record(5, "2026-12-17") }
    invalid(/date \(YYYY-MM-DD\) or an ISO 8601 time/) { record(5, "last tuesday") }
    invalid(/not both/) { Metrics.record({ "metric" => "groceries", "value" => 1, "points" => [ { "value" => 2 } ] }, by: @writer) }
    invalid(/list of 1 to 100/) { Metrics.record({ "metric" => "groceries", "points" => [] }, by: @writer) }
    invalid(/points\[1\]: value is a number/) do
      Metrics.record({ "metric" => "groceries", "points" => [ { "value" => 1, "at" => "2026-12-14" }, { "value" => "x", "at" => "2026-12-15" } ] }, by: @writer)
    end
    invalid(/two points share 2026-12-14T00:00:00Z/) do
      Metrics.record({ "metric" => "groceries", "points" => [ { "value" => 1, "at" => "2026-12-14" }, { "value" => 2, "at" => "2026-12-14" } ] }, by: @writer)
    end
    assert_raises(Metrics::NotFound) { record(1, metric: "nothing") }
    assert_equal 0, MetricPoint.count

    batch = Metrics.record({ "metric" => "groceries", "points" => [ { "value" => 1, "at" => "2026-12-14" }, { "value" => -2.5, "at" => "2026-12-15T08:00:00Z" } ] }, by: @writer)
    assert_equal [ 2, -1.5 ], [ batch["changed"], batch["this"]["value"] ]
  end

  test "how a metric stands: this period so far, the last full one, the one before, and the trend between them" do
    define
    record(150, "2026-11-30")                     # the week before last
    record(120, "2026-12-07")
    record(90.5, "2026-12-09T18:00:00Z")          # last week: 210.5, over the line
    record(40, "2026-12-15")                      # this week so far

    standing = Metrics.list["metrics"].sole
    assert_equal({ "at" => "2026-12-15T00:00:00Z", "value" => 40.0 }, standing["latest"])
    assert_equal({ "from" => "2026-12-14", "to" => "2026-12-20", "value" => 40.0, "points" => 1, "on_target" => true, "partial" => true }, standing["this"])
    assert_equal({ "from" => "2026-12-07", "to" => "2026-12-13", "value" => 210.5, "points" => 2, "on_target" => false }, standing["last"])
    assert_equal [ 150.0, true ], standing["before"].values_at("value", "on_target")
    assert_equal "worse", standing["trend"], "lower is better, and last week was higher than the one before"

    Metrics.define({ "name" => "groceries", "better" => "higher" }, owner: @principal)
    assert_equal [ "better", true ], [ Metrics.list["metrics"].sole["trend"], Metrics.list["metrics"].sole["last"]["on_target"] ]
  end

  test "a period nobody reported in is absent, and there is no trend across it" do
    define
    record(150, "2026-11-30")
    standing = Metrics.list["metrics"].sole
    assert_equal %w[before latest], (standing.keys & %w[this last before latest trend]).sort
  end

  test "each aggregate folds a period its own way" do
    { "sum" => 12.0, "mean" => 4.0, "last" => 3.0, "min" => 2.0, "max" => 7.0 }.each do |aggregate, expected|
      define(name: "m-#{aggregate}", aggregate: aggregate, target: nil)
      [ [ 7, "2026-12-07" ], [ 2, "2026-12-08" ], [ 3, "2026-12-09" ] ].each { |value, at| record(value, at, metric: "m-#{aggregate}") }
      assert_equal expected, Metrics.read("metric" => "m-#{aggregate}")["series"].sole["value"], aggregate
    end
  end

  test "near a target, within the tolerance is on it and closer is better" do
    define(name: "nursery", title: "Nursery temperature", unit: "F", aggregate: "mean", period: "day", better: "near", target: 69, tolerance: 1.5)
    record(73, "2026-12-14", metric: "nursery")
    record(70, "2026-12-15", metric: "nursery")
    nursery = Metrics.list["metrics"].sole
    assert_equal [ 1.5, true, false, "better" ], [ nursery["tolerance"], nursery.dig("last", "on_target"), nursery.dig("before", "on_target"), nursery["trend"] ]
  end

  test "a read folds by the grain asked for, sums the series up, and keeps the newest when there are too many" do
    define(period: "month", target: 400)
    record(100, "2026-10-03")
    record(250, "2026-11-10")
    record(200, "2026-11-20")
    record(40, "2026-12-15")

    months = Metrics.read("metric" => "groceries")
    assert_equal "month", months["by"]
    assert_equal "2026-01-01T00:00:00Z", months["from"], "twelve periods back, this one included"
    assert_equal [ [ "2026-10-01", "2026-10-31", 100.0, true, nil ], [ "2026-11-01", "2026-11-30", 450.0, false, nil ], [ "2026-12-01", "2026-12-31", 40.0, true, true ] ],
                 months["series"].map { |p| p.values_at("from", "to", "value", "on_target", "partial") }
    assert_equal({ "count" => 3, "min" => 40.0, "max" => 450.0, "mean" => 196.666667, "first" => 100.0, "latest" => 40.0,
                   "change" => -60.0, "trend" => "better" }, months["summary"])

    weeks = Metrics.read("metric" => "groceries", "by" => "week", "from" => "2026-11-01", "to" => "2026-11-20")
    assert_equal [ [ "2026-11-09", 250.0 ], [ "2026-11-16", 200.0 ] ], weeks["series"].map { |p| p.values_at("from", "value") }, "to a date includes that day"
    assert_not weeks["series"].first.key?("on_target"), "the target is a month's, not a week's"

    points = Metrics.read("metric" => "groceries", "by" => "points", "limit" => 2)
    assert_equal [ [ 200.0, 40.0 ], true ], [ points["series"].map { |p| p["value"] }, points["truncated"] ]
    assert_equal({ "count" => 0 }, Metrics.read("metric" => "groceries", "from" => "2026-12-16T00:00:00Z")["summary"])

    invalid(/by is one of/) { Metrics.read("metric" => "groceries", "by" => "year") }
    invalid(/from must be before to/) { Metrics.read("metric" => "groceries", "from" => "2026-12-01", "to" => "2026-11-01") }
    invalid(/limit is a whole number/) { Metrics.read("metric" => "groceries", "limit" => 0) }
  end

  test "periods are the household's days, not UTC's" do
    was = ENV["HOB_TIME_ZONE"]
    ENV["HOB_TIME_ZONE"] = "America/Los_Angeles"
    define(period: "day")
    record(5, "2026-12-15T07:30:00Z")              # 23:30 on the 14th in Los Angeles
    record(7, "2026-12-15")                        # the 15th there: 08:00 UTC
    assert_equal "2026-12-15T08:00:00Z", MetricPoint.order(:at).last.at.utc.iso8601
    assert_equal [ [ "2026-12-14", 5.0 ], [ "2026-12-15", 7.0 ] ], Metrics.read("metric" => "groceries")["series"].map { |p| p.values_at("from", "value") }
  ensure
    ENV["HOB_TIME_ZONE"] = was
  end

  test "a retired metric takes no more points, keeps the ones it has, and can be counted again" do
    define
    record(10, "2026-12-14")
    assert_equal %w[retired], Metrics.define({ "name" => "groceries", "retired" => true }, owner: @principal)["changed"]
    invalid(/is retired/) { record(5) }
    assert_empty Metrics.list["metrics"]
    assert_equal 10.0, Metrics.list("retired" => true)["metrics"].sole.dig("this", "value")
    Metrics.define({ "name" => "groceries", "retired" => false }, owner: @principal)
    assert_equal 1, record(5)["changed"]
  end

  test "delete takes a stretch of points and leaves the metric, or takes the metric and all of them" do
    define
    %w[2026-12-07 2026-12-08 2026-12-14].each { |day| record(10, day) }
    assert_equal({ "metric" => "groceries", "points" => 2, "removed" => false }, Metrics.delete("metric" => "groceries", "to" => "2026-12-08"))
    invalid(/date \(YYYY-MM-DD\)/) { Metrics.delete("metric" => "groceries", "from" => "") }
    assert_equal({ "metric" => "groceries", "points" => 1, "removed" => true }, Metrics.delete("metric" => "groceries"))
    assert_equal [ 0, 0 ], [ Metric.count, MetricPoint.count ]
  end

  test "a metric above the caller's clearance is not there to list, read, or report to" do
    define(name: "weight", unit: "lb", aggregate: "mean", realm: "personal")
    record(171.5, "2026-12-14", metric: "weight")
    clearance!("household")
    assert_empty Metrics.list["metrics"]
    assert_raises(Metrics::NotFound) { Metrics.read("metric" => "weight") }
    assert_raises(Metrics::NotFound) { record(170, metric: "weight") }
    assert_equal 0, MetricPoint.count
  end

  test "whose narrows the list to one person's" do
    define
    assert_equal 1, Metrics.list("whose" => "tester")["metrics"].size
    assert_raises(Metrics::NotFound) { Metrics.list("whose" => "nobody") }
    assert_empty Metrics.list("whose" => "muse")["metrics"]
  end
end
