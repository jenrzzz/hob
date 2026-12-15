module Sentinel
  module Native
    # intentions.list: what was promised, and how the weeks have gone.
    class IntentionsList < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.list",
        "description" => "List the intentions people in the household have set for their weeks: the line each must stay " \
                         "under or reach, how its number is measured, the stake and reward, the witnesses, any change " \
                         "waiting to come into force, and the latest verdicts. `due: true` marks one whose last week has " \
                         "no verdict yet. Weeks run Monday to Sunday and are named by their Monday. Returns { this_week, " \
                         "last_week, intentions: [#{INTENTION_JSON} plus due and verdicts: [#{VERDICT_JSON}]] }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "whose" => { "type" => "string", "description" => "Only this person's: a principal name (jenner)" },
            "ended" => { "type" => "boolean", "description" => "Include intentions that have ended (default false)" },
            "verdicts" => { "type" => "integer", "minimum" => 0, "maximum" => Intentions::VERDICTS_LIMIT,
                            "description" => "How many past verdicts to show for each (default #{Intentions::VERDICTS_SHOWN})" }
          },
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions.list(arguments)
      end
    end
  end
end
