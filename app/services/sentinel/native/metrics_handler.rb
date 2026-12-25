module Sentinel
  module Native
    # What the metrics.* handlers share (METRICS.md). They are thin: Metrics
    # does the work, at the agent's clearance, so the metrics an agent can
    # reach are the ones RLS shows it. Who reports is the request's principal
    # and surface, never an argument.
    class MetricsHandler < Base
      METRIC = { "type" => "string", "description" => "The metric's name, as metrics.list shows it" }.freeze
      VALUE = { "type" => "number", "description" => "The reading, in the metric's unit" }.freeze
      AT = { "type" => "string",
             "description" => "When the value was true: a date (YYYY-MM-DD, the household's day) or an ISO 8601 time. Default: now" }.freeze
      NOTE = { "type" => "string", "maxLength" => MetricPoint::NOTE_LIMIT, "description" => "Anything a reader should know about this reading" }.freeze
      SOURCE = { "type" => "string", "maxLength" => MetricPoint::SOURCE_LIMIT, "description" => "Where you read it: a URL, a capability, a meter" }.freeze
      FROM = { "type" => "string", "description" => "A date (YYYY-MM-DD) or ISO 8601 time to start from" }.freeze
      TO = { "type" => "string", "description" => "A date (the whole day is included) or ISO 8601 time to stop before" }.freeze
      METRIC_JSON = "{ id, name, title, unit, measure, aggregate, period, better, target, tolerance, whose, proposed_by, " \
                    "retired_at, realm, created_at, updated_at }".freeze
      PERIOD_JSON = "{ from, to, value, points, on_target, partial }".freeze
      POINT_JSON = "{ at, value, note, source, written_by: { principal, surface } }".freeze

      private

      def writer
        Metrics::Writer.from(request)
      end

      # The person who said yes: the one who confirmed an agent's request,
      # or the person calling (Mcp), who needs no one's confirmation.
      def person
        decider = request.respond_to?(:decider) ? request.decider : nil
        return decider if decider&.trusted?

        request.principal if request.principal&.trusted?
      end

      def agent
        request.principal if request.principal&.agent?
      end
    end
  end
end
