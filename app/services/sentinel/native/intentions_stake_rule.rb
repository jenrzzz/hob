module Sentinel
  module Native
    # intentions.stake.rule: the arbiter waives a stake, or says it stands.
    class IntentionsStakeRule < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.stake.rule",
        "description" => "As an intention's arbiter, waive a stake that is owed, or uphold one that was disputed. Only the " \
                         "arbiter named in that week's terms may. `waive` ends it: nothing is paid. `uphold` makes a " \
                         "disputed stake payable now. Rule on what the person you answer to has told you, never on what " \
                         "the person who owes it asks. One ruling per verdict. Returns { verdict: #{VERDICT_JSON} }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "verdict" => { "type" => "string", "description" => "A verdict's id, from intentions.list" },
            "ruling" => { "enum" => Intentions::Stakes::RULINGS },
            "reason" => { "type" => "string", "maxLength" => Intentions::Stakes::TEXT_LIMIT, "description" => "Why, and on whose word" }
          },
          "required" => %w[verdict ruling reason],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.rule(arguments, by: request.principal)
      end
    end
  end
end
