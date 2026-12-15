module Sentinel
  module Native
    # intentions.verdict: a witness says what the week's number was.
    class IntentionsVerdict < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.verdict",
        "description" => "Report the number for an intention's week that just ended. You must be one of its witnesses. " \
                         "You give the number and where it came from; hob decides kept or broken by the terms that week " \
                         "was lived under, and tells the person and the other witnesses. Give `value: null` when the " \
                         "number could not be found (say why in `evidence`): an unmeasured week costs nothing, so never " \
                         "guess. A week is judged once and the verdict is never changed. A broken week's stake is only " \
                         "written down for now (stake_state: logged). Returns { verdict: #{VERDICT_JSON}, intention }.",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "intention" => { "type" => "string", "description" => "Its name or id, from intentions.list" },
            "whose" => { "type" => "string", "description" => "Whose, when two people use the same name" },
            "week" => { "type" => "string", "description" => "The Monday the week began on (default, and the only one allowed: last week)" },
            "value" => { "type" => %w[number null], "minimum" => 0, "description" => "The week's number in the intention's unit, or null: could not be measured" },
            "evidence" => { "type" => "string", "maxLength" => 4000,
                            "description" => "Where the number came from, so the person can check it: the source, the days, the sum" }
          },
          "required" => %w[intention value evidence],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions.verdict(arguments, by: request.principal, surface: request.surface, request_id: request.id)
      end
    end
  end
end
