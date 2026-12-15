module Sentinel
  module Native
    # intentions.stake.begin: the payer asks what to pay, and where.
    class IntentionsStakeBegin < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.stake.begin",
        "description" => "Start paying a stake that has fallen due (the mission names the verdict). Only the agent that " \
                         "pays stakes may. Returns { verdict, amount, currency, recipient: { name, title, url, domains }, " \
                         "contributor: the details the form asks of the giver, card_fields: what intentions.stake.fill " \
                         "can type, rules }. Refused when the stake is not due, was settled, or would pass the weekly cap.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "verdict" => { "type" => "string", "description" => "A verdict's id, from intentions.list" }
          },
          "required" => %w[verdict],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.start(arguments, by: request.principal)
      end
    end
  end
end
