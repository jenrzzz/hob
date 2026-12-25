module Sentinel
  module Native
    # metrics.define: start counting something, or change how it is counted.
    # Only a person approves it, and a new metric is theirs.
    class MetricsDefine < MetricsHandler
      CAPABILITY = {
        "name" => "metrics.define",
        "description" => "Define a metric, or change one by its name. A person always confirms this, and a new metric " \
                         "belongs to whoever confirms. A new one needs title, unit, measure and better. `aggregate` is how a " \
                         "period's points become its number: sum for amounts that add up (money spent, energy used, minutes " \
                         "of something), mean for levels (a weight, a temperature), last for a running total or balance, or " \
                         "min or max. `period` is the grain it is judged at. `target` is the line a period's number is held " \
                         "to: at or under it when better is lower, at or over when higher, within `tolerance` of it when " \
                         "near. Changing one changes how every past period reads; its points are untouched. `retired: true` " \
                         "stops the counting and keeps the points. name and realm never change. Returns { metric: " \
                         "#{METRIC_JSON}, created, changed: [what was changed] }.",
        "kind" => "act",
        "realm" => "household",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "name" => { "type" => "string", "description" => "lowercase, digits, '.', '_' or '-': what everyone reports it by (groceries)" },
            "title" => { "type" => "string", "maxLength" => 200, "description" => "What it is, in the person's words" },
            "unit" => { "type" => "string", "maxLength" => 40, "description" => "What the number counts: USD, kWh, hours, lb" },
            "measure" => { "type" => "string", "maxLength" => 2000,
                           "description" => "How the number is found, exactly enough that two reporters would agree" },
            "aggregate" => { "enum" => Metric::AGGREGATES, "description" => "How a period's points become one number (default sum)" },
            "period" => { "enum" => Metric::PERIODS, "description" => "The grain it is judged at (default week, from Monday)" },
            "better" => { "enum" => Metric::BETTER, "description" => "Which way the number should go; near needs a target" },
            "target" => { "type" => %w[number null], "description" => "The line a period's number is held to; null: only the trend matters" },
            "tolerance" => { "type" => %w[number null], "minimum" => 0, "description" => "near: how far from target still counts (default 0)" },
            "retired" => { "type" => "boolean", "description" => "true: stop counting it and keep its points; false: count it again" },
            "realm" => { "type" => "string", "description" => "household, personal, or intimate; at most your own. Default: yours" }
          },
          "required" => %w[name],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Metrics.define(arguments, owner: person, proposed_by: agent, request_id: request.id)
      end
    end
  end
end
