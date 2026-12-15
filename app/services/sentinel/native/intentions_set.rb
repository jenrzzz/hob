module Sentinel
  module Native
    # intentions.set: a person makes a promise, or changes one. A person
    # always confirms, and the intention is theirs.
    class IntentionsSet < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.set",
        "description" => "Set a weekly intention for a person, or change one by its name. A person always confirms this, " \
                         "and the intention belongs to whoever confirms. A new one needs title, direction, threshold, " \
                         "unit, measure and witnesses, and is first judged for the next full week. Making one harder (a " \
                         "stricter threshold, a larger stake, another witness) is in force from the week in progress. " \
                         "Making one easier (a looser threshold, a smaller stake, a witness gone, another measure, unit " \
                         "or direction, other recipients, an arbiter) or ending it waits at least #{Intentions::DELAY_DAYS} days, to the Monday after. " \
                         "Returns { intention: #{INTENTION_JSON}, created, in_force: { term: the Monday it applies from } }.",
        "kind" => "act",
        "realm" => "household",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "name" => { "type" => "string", "description" => "lowercase, digits, '.', '_' or '-': what to change it by later (kat-hours)" },
            "title" => { "type" => "string", "description" => "The promise in the person's words" },
            "direction" => { "enum" => Intention::DIRECTIONS, "description" => "at_most: stay at or under the threshold; at_least: reach it" },
            "threshold" => { "type" => "number", "minimum" => 0 },
            "unit" => { "type" => "string", "description" => "What the number counts: hours, runs, pages" },
            "measure" => { "type" => "string", "description" => "How a witness finds the week's number, exactly enough that two witnesses would agree" },
            "stake" => { "type" => "number", "minimum" => 0, "description" => "What a broken week costs (default 0)" },
            "currency" => { "type" => "string", "description" => "USD (default), USDC" },
            "reward" => { "type" => "string", "description" => "What a kept week earns; the person gives it to themselves" },
            "witnesses" => { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1,
                             "description" => "Principal names, the whole set: who may report the week's number, and who hears the verdict" },
            "forfeit_to" => { "type" => "array", "items" => { "type" => "string" },
                              "description" => "Recipient names (intentions.recipients), the whole set: where a broken week's stake is " \
                                               "paid. Without any, a stake is only written down. Naming them for the first time is in " \
                                               "force at once; any later change waits" },
            "arbiter" => { "type" => %w[string null],
                           "description" => "A principal who may waive a stake, and rules when the person disputes one. Gaining or " \
                                            "changing one waits; null removes it at once" },
            "starts_on" => { "type" => "string", "description" => "The Monday of the first week judged (default: the next full week)" },
            "ends_on" => { "type" => [ "string", "null" ], "description" => "The Monday it stops from; null: it runs until ended" },
            "realm" => { "type" => "string", "description" => "household, personal, or intimate (default: your clearance); every witness must be cleared for it" }
          },
          "required" => %w[name],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions.set(arguments, by: person)
      end
    end
  end
end
