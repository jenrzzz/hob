module Sentinel
  module Native
    # metrics.delete: take a metric, or a stretch of its points, away for
    # good. Only a person approves it.
    class MetricsDelete < MetricsHandler
      CAPABILITY = {
        "name" => "metrics.delete",
        "description" => "Remove a metric and every point of it, or with `from` or `to` only the points in that stretch " \
                         "(the metric stays). A person always confirms this, and nothing removed comes back: to stop " \
                         "counting and keep the history, retire the metric with metrics.define instead, and to fix one wrong " \
                         "reading, report its `at` again with metrics.record. Returns { metric, points: how many were " \
                         "removed, removed: whether the metric itself went }.",
        "kind" => "act",
        "realm" => "household",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => { "metric" => METRIC, "from" => FROM, "to" => TO },
          "required" => %w[metric],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Metrics.delete(arguments)
      end
    end
  end
end
