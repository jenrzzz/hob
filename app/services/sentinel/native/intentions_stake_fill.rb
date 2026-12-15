module Sentinel
  module Native
    # intentions.stake.fill: hob types a card field the payer never sees.
    class IntentionsStakeFill < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.stake.fill",
        "description" => "Have hob type one card field into a donation form, in a browse session you opened for this stake. " \
                         "You give the field's ref from the newest snapshot and which card field it is; hob types the " \
                         "value and you never see it: it is taken out of every page the session returns from then on, " \
                         "and the session takes no more screenshots. The tab must be on the recipient's form, and the " \
                         "session must have been opened with exactly the recipient's domains. #{BrowseHandler::STATE}",
        "kind" => "act",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "verdict" => { "type" => "string", "description" => "A verdict's id, from intentions.list" },
            "session" => BrowseHandler::SESSION,
            "ref" => { "type" => "string", "pattern" => "^(f\\d+)?e\\d+$", "description" => "The field, from the newest snapshot" },
            "field" => { "enum" => Intentions::Stakes::CARD_FIELDS,
                         "description" => "card_expiry is MM/YY for a single field; card_exp_month and card_exp_year for two" }
          },
          "required" => %w[verdict session ref field],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.fill(arguments, by: request.principal).merge("notice" => Browse::NOTICE)
      end
    end
  end
end
