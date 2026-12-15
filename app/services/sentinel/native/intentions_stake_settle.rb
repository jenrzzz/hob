module Sentinel
  module Native
    # intentions.stake.settle: the payer says how the payment ended.
    class IntentionsStakeSettle < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.stake.settle",
        "description" => "Report how paying a stake ended. `paid`: the form confirmed the contribution; give the " \
                         "confirmation as the page gave it (number, amount, the committee's name). This settles the stake " \
                         "for good and tells everyone watching, so never report it without a confirmation page. " \
                         "`failed`: say what happened; hob tries again later, at another recipient when there is one. " \
                         "Either way the stake's browse sessions are closed. Returns { verdict: #{VERDICT_JSON} }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "verdict" => { "type" => "string", "description" => "A verdict's id, from intentions.list" },
            "outcome" => { "enum" => Intentions::Stakes::OUTCOMES },
            "recipient" => { "type" => "string", "description" => "The recipient's name, from intentions.stake.begin" },
            "receipt" => { "type" => "string", "maxLength" => Intentions::Stakes::TEXT_LIMIT,
                           "description" => "paid: the confirmation, as the page gave it; failed: what went wrong" }
          },
          "required" => %w[verdict outcome recipient receipt],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.settle(arguments, by: request.principal)
      end
    end
  end
end
