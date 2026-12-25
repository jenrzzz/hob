require "test_helper"

# metrics.* (METRICS.md): how an outside agent reads and reports the
# household's numbers. Reporting is the agent's to do; what is counted, and
# taking any of it away, is a person's to approve.
class MetricsCapabilitiesTest < ActiveSupport::TestCase
  READS = %w[metrics.list metrics.read].freeze
  PERSON = %w[metrics.define metrics.delete].freeze

  setup do
    travel_to Time.utc(2026, 12, 16, 12)
    native_capabilities!
    @muse, = agent("muse")
    policy!(@muse, "metrics.*", "allow")
  end

  def submit(capability, arguments = {}, agent: @muse, realm: "household", **more)
    arguments = arguments.merge(more)
    as(agent, realm: realm) { Sentinel.submit!(agent: agent, capability: capability, arguments: arguments, reason: "watching the grocery bill") }
  end

  def completed(capability, arguments = {})
    request = submit(capability, arguments)
    assert_equal "completed", request.status, request.error.to_s
    request.result
  end

  def confirmed(capability, arguments = {})
    request = submit(capability, arguments)
    assert_equal "pending", request.status, "#{capability} waits for a person"
    Sentinel.decide!(request, decision: "allow", decider: @principal)
    assert_equal "completed", request.status, request.error.to_s
    request.result
  end

  def groceries!
    confirmed("metrics.define", "name" => "groceries", "title" => "Grocery spending", "unit" => "USD", "better" => "lower",
                                "measure" => "Every grocery transaction in the budget", "target" => 200)
  end

  test "sync! registers five capabilities at household, closed, and marks the two that only a person may approve" do
    caps = Capability.where("name LIKE 'metrics.%'").index_by(&:name)
    assert_equal (READS + PERSON + %w[metrics.record]).sort, caps.keys.sort
    assert_equal READS.sort, caps.values.select { |c| c.kind == "read" }.map(&:name).sort
    assert_equal PERSON.sort, caps.values.select(&:requires_person?).map(&:name).sort
    caps.each_value do |cap|
      assert_equal "household", cap.realm
      assert_equal false, cap.input_schema["additionalProperties"], cap.name
      assert cap.description.length > 80, "#{cap.name}: agents read these"
    end
    assert_equal Metrics::LIST_FILTERS.sort, caps["metrics.list"].input_schema["properties"].keys.sort
    assert_equal Metrics::READ_ATTRIBUTES.sort, caps["metrics.read"].input_schema["properties"].keys.sort
    assert_equal Metrics::RECORD_ATTRIBUTES.sort, caps["metrics.record"].input_schema["properties"].keys.sort
    assert_equal Metrics::POINT_ATTRIBUTES.sort, caps["metrics.record"].input_schema.dig("properties", "points", "items", "properties").keys.sort
    assert_equal Metrics::DEFINE_ATTRIBUTES.sort, caps["metrics.define"].input_schema["properties"].keys.sort
    assert_equal Metrics::DELETE_ATTRIBUTES.sort, caps["metrics.delete"].input_schema["properties"].keys.sort
  end

  test "an allow rule does not let an agent define a metric: a person confirms it and it is theirs" do
    request = submit("metrics.define", "name" => "groceries", "title" => "Grocery spending", "unit" => "USD",
                                       "better" => "lower", "measure" => "Every grocery transaction")
    assert_equal "pending", request.status
    assert_match(/only a person may approve metrics.define/, request.rationale)
    assert_equal 0, Metric.count

    Sentinel.decide!(request, decision: "allow", decider: @principal)
    metric = Metric.sole
    assert_equal [ @principal, @muse, request.id, "household" ], [ metric.principal, metric.proposed_by, metric.sentinel_request_id, metric.realm ]
  end

  test "an agent reports and reads straight through, with the request's provenance" do
    groceries!
    reported = completed("metrics.record", "metric" => "groceries", "points" => [ { "value" => 120, "at" => "2026-12-07" },
                                                                                 { "value" => 40.5, "at" => "2026-12-15" } ])
    assert_equal [ 2, 0, 40.5 ], [ reported["changed"], reported["unchanged"], reported.dig("this", "value") ]
    point = MetricPoint.order(:at).last
    assert_equal [ @muse, "muse" ], [ point.written_by, point.surface ]
    assert_equal SentinelRequest.where(capability: Capability.find_by(name: "metrics.record")).sole.id, point.sentinel_request_id

    listed = completed("metrics.list")["metrics"].sole
    assert_equal [ "groceries", 120.0, true ], [ listed["name"], listed.dig("last", "value"), listed.dig("last", "on_target") ]
    assert_equal [ 120.0, 40.5 ], completed("metrics.read", "metric" => "groceries", "by" => "points")["series"].map { |p| p["value"] }
  end

  test "a bad report fails the request with the reason" do
    groceries!
    request = submit("metrics.record", "metric" => "groceries", "value" => 5, "at" => "2027-01-01")
    assert_equal "failed", request.status
    assert_match(/in the future/, request.error)
    assert_match(/NotFound/, submit("metrics.read", "metric" => "nothing").error)
  end

  test "an agent cannot see or report to a metric above its clearance" do
    Metrics.define({ "name" => "weight", "title" => "Weight", "unit" => "lb", "better" => "lower", "aggregate" => "mean",
                     "measure" => "The scale, mornings", "realm" => "personal" }, owner: @principal)
    assert_empty completed("metrics.list")["metrics"]
    assert_match(/NotFound/, submit("metrics.record", "metric" => "weight", "value" => 170).error)
    assert_equal 0, MetricPoint.count
  end

  test "taking points or a metric away waits for a person, then happens" do
    groceries!
    completed("metrics.record", "metric" => "groceries", "value" => 120, "at" => "2026-12-07")
    assert_equal({ "metric" => "groceries", "points" => 1, "removed" => true }, confirmed("metrics.delete", "metric" => "groceries"))
    assert_equal 0, Metric.count
  end

  test "a person's own assistant gets the same tools, and defines without anyone's confirmation" do
    tools = Mcp.tools("household")
    assert_equal %w[metrics_define metrics_delete metrics_list metrics_read metrics_record], tools.keys.grep(/\Ametrics_/).sort

    as(@principal, realm: "household", surface: "test") do
      made = Mcp.call("metrics_define", "name" => "steps", "title" => "Steps", "unit" => "steps", "better" => "higher",
                                        "measure" => "The watch's count for the day", "period" => "day", "target" => 8000)
      assert_equal [ true, "tester", nil ], [ made["created"], made.dig("metric", "whose"), made.dig("metric", "proposed_by") ]
      reported = Mcp.call("metrics_record", "metric" => "steps", "value" => 9120, "at" => "2026-12-15")
      assert_equal [ 1, true ], [ reported["changed"], reported.dig("last", "on_target") ]
      assert_equal [ "tester", "test" ], MetricPoint.sole.then { |point| [ point.written_by.name, point.surface ] }
    end
  end
end
