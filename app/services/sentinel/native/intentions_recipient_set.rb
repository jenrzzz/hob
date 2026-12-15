module Sentinel
  module Native
    # intentions.recipient.set: a person names somewhere a stake can go.
    class IntentionsRecipientSet < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.recipient.set",
        "description" => "Add a recipient a broken week's stake can be paid to (a committee's donation form), or enable, " \
                         "disable, or re-cap one by its name. A person always confirms this. What a recipient is (name, " \
                         "url, domains) cannot be changed once made: disable it and add another. An intention pays only " \
                         "the recipients its own `forfeit_to` names. Returns { recipient, created }.",
        "kind" => "act",
        "realm" => "household",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "name" => { "type" => "string", "description" => "lowercase, digits, '.', '_' or '-'" },
            "title" => { "type" => "string", "description" => "The committee's name, as a person would say it" },
            "url" => { "type" => "string", "description" => "Its donation form (https)" },
            "domains" => { "type" => "array", "items" => { "type" => "string" },
                           "description" => "Other hosts the form uses, such as its payment processor; the form's own is always included" },
            "note" => { "type" => "string" },
            "yearly_cap" => { "type" => %w[number null], "description" => "The most it is paid in a calendar year; null: no limit" },
            "enabled" => { "type" => "boolean" },
            "realm" => { "type" => "string", "description" => "household (default: your clearance), personal, or intimate" }
          },
          "required" => %w[name],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.recipient_set(arguments, by: person)
      end
    end
  end
end
