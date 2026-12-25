module Sentinel
  module Native
    # metrics.record: report a reading, or a batch of them.
    class MetricsRecord < MetricsHandler
      CAPABILITY = {
        "name" => "metrics.record",
        "description" => "Report readings for a metric: one `value` (with `at`, `note`, `source`), or up to " \
                         "#{Metrics::BATCH_LIMIT} `points`, all or nothing. Read the metric's `measure` first and report " \
                         "what it says to count, in its unit; never estimate a number you could not find. A point is found " \
                         "by its instant: reporting the same `at` with the same value writes nothing (unchanged), so sending " \
                         "a whole history again is safe, and the same `at` with another value corrects the point. Name a " \
                         "daily reading by its date so it stays one point. For a summed metric report each amount once, at " \
                         "the time it happened. Returns { metric, unit, points: [#{POINT_JSON}], changed, unchanged, this, " \
                         "last: #{PERIOD_JSON}, trend }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "metric" => METRIC, "value" => VALUE, "at" => AT, "note" => NOTE, "source" => SOURCE,
            "points" => {
              "type" => "array", "minItems" => 1, "maxItems" => Metrics::BATCH_LIMIT,
              "description" => "Several readings at once, each with its own `at`; give these or `value`, not both",
              "items" => { "type" => "object", "properties" => { "value" => VALUE, "at" => AT, "note" => NOTE, "source" => SOURCE },
                           "required" => %w[value at], "additionalProperties" => false }
            }
          },
          "required" => %w[metric],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Metrics.record(arguments, by: writer)
      end
    end
  end
end
