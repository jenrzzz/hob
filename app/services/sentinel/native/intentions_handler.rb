module Sentinel
  module Native
    # What the intentions.* handlers share (INTENTIONS.md). They are thin:
    # Intentions does the work, at the agent's clearance.
    class IntentionsHandler < Base
      INTENTION_JSON = "{ id, name, whose, title, direction, threshold, unit, measure, stake, currency, reward, witnesses, " \
                       "starts_on, ends_on, judged_this_week, pending: [{ <terms>, in_force_from }], realm }".freeze
      VERDICT_JSON = "{ id, intention, week, week_ends, value, outcome: kept | broken | unmeasured, threshold, direction, " \
                     "unit, stake_owed, currency, stake_state, evidence, judged_by, judged_at, realm }".freeze

      private

      # The person an intention belongs to: whoever confirmed the request,
      # or the person calling (Mcp), who needs no one's confirmation.
      def person
        decider = request.respond_to?(:decider) ? request.decider : nil
        decider&.trusted? ? decider : request.principal
      end
    end
  end
end
