module Sentinel
  module Native
    # metrics.list: what the household counts, and how each number stands.
    class MetricsList < MetricsHandler
      CAPABILITY = {
        "name" => "metrics.list",
        "description" => "List the metrics the household keeps: for each, what it counts and in what unit, how a period's " \
                         "points become one number (`aggregate` over a `period`: a day, a week from Monday, a month), which " \
                         "way is `better`, and the `target` if there is one. With it, how it stands: the `latest` point, " \
                         "`this` period so far (partial: true), the `last` full period and the one `before` it, and `trend`: " \
                         "better, worse or flat, the last full period against the one before. A period nobody reported in is " \
                         "absent, not zero. Returns { today, metrics: [#{METRIC_JSON} plus latest: { at, value }, this, last, " \
                         "before: #{PERIOD_JSON}, trend] }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "whose" => { "type" => "string", "description" => "Only this person's: a principal name (jenner)" },
            "retired" => { "type" => "boolean", "description" => "Include metrics that are no longer counted (default false)" }
          },
          "additionalProperties" => false
        }
      }.freeze

      def call
        Metrics.list(arguments)
      end
    end
  end
end
