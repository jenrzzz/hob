module Sentinel
  module Native
    # metrics.read: one metric's numbers over time.
    class MetricsRead < MetricsHandler
      CAPABILITY = {
        "name" => "metrics.read",
        "description" => "Read one metric over a stretch of time, oldest first. `by` folds it: day, week or month gives one " \
                         "number per period using the metric's aggregate (default: the metric's own period), and points " \
                         "gives every reading as it was reported. Without `from` it goes back #{Metrics::DEFAULT_PERIODS} " \
                         "periods. Periods are the household's days, weeks from Monday and months, named by their first day; " \
                         "one nobody reported in is absent, not zero, and the one in progress is partial: true. `summary` is " \
                         "the count, min, max and mean of the series, its first and latest numbers, the change between them, " \
                         "and whether that is better, worse or flat. Returns { metric: #{METRIC_JSON}, by, from, to, series: " \
                         "[#{PERIOD_JSON}] or [#{POINT_JSON}], summary, truncated }; truncated: true means only the newest " \
                         "`limit` are here.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "metric" => METRIC,
            "by" => { "enum" => Metrics::GRAINS, "description" => "How to fold the points (default: the metric's period)" },
            "from" => FROM, "to" => TO,
            "limit" => { "type" => "integer", "minimum" => 1, "maximum" => Metrics::MAX_LIMIT,
                         "description" => "The most periods or points to return, newest kept (default #{Metrics::DEFAULT_LIMIT})" }
          },
          "required" => %w[metric],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Metrics.read(arguments)
      end
    end
  end
end
