module Sentinel
  module Native
    # intentions.stake.dispute: the person says the count was wrong.
    class IntentionsStakeDispute < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.stake.dispute",
        "description" => "Dispute a broken week's stake on the person's behalf, when they say the count was wrong. A person " \
                         "always confirms this, and it must be the person whose intention it is. Only within the " \
                         "#{Intentions::Stakes::GRACE.inspect} after the verdict, only once, and only when the intention " \
                         "named an arbiter. It holds the payment until the arbiter rules, or until " \
                         "#{Intentions::Stakes::DISPUTE_WINDOW.inspect} after the verdict, when it is paid anyway. " \
                         "Returns { verdict: #{VERDICT_JSON} }.",
        "kind" => "act",
        "realm" => "household",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "verdict" => { "type" => "string", "description" => "A verdict's id, from intentions.list" },
            "reason" => { "type" => "string", "maxLength" => Intentions::Stakes::TEXT_LIMIT,
                          "description" => "What was miscounted, in the person's words: the arbiter reads it" }
          },
          "required" => %w[verdict reason],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.dispute(arguments, by: person)
      end
    end
  end
end
