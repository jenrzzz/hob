module Sentinel
  module Native
    # intentions.recipients: where a stake can go.
    class IntentionsRecipients < IntentionsHandler
      CAPABILITY = {
        "name" => "intentions.recipients",
        "description" => "List the recipients a broken week's stake can be paid to: each one's donation form, the domains a " \
                         "payment visit may touch, its yearly cap, and whether it is enabled. `armed` says whether hob " \
                         "holds a card and a weekly cap, without which nothing is paid. Returns { recipients: [{ name, " \
                         "title, url, domains, note, yearly_cap, enabled, realm }], armed }.",
        "kind" => "read",
        "realm" => "household",
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "enabled" => { "type" => "boolean", "description" => "Only the enabled ones (default false: all)" }
          },
          "required" => %w[],
          "additionalProperties" => false
        }
      }.freeze

      def call
        Intentions::Stakes.recipients(enabled_only: arguments["enabled"] == true)
      end
    end
  end
end
