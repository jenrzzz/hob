module Sentinel
  module Native
    # oidc.group.create (OIDC.md): a new group. A person always confirms.
    class OidcGroupCreate < OidcGroupHandler
      CAPABILITY = {
        "name" => "oidc.group.create",
        "description" => "Ask to make a group at the household's OIDC provider (Pocket ID), optionally with people in it. It lets " \
                         "nobody into anything until an app's client is limited to it (oidc.client.provision). A person always " \
                         "confirms this. People must already have accounts: see oidc.groups. Returns { group }.",
        "kind" => "act",
        "realm" => "personal",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "group" => GROUP, "reason" => REASON,
            "label" => { "type" => "string", "minLength" => 2, "maxLength" => 50, "description" => "What people see; made from the name if not given" },
            "members" => PEOPLE.merge("description" => "Usernames to put in it")
          },
          "required" => %w[group],
          "additionalProperties" => false
        }
      }.freeze

      def call
        answer { |groups| groups.create(name: require_argument(:group), label: arguments["label"], members: arguments["members"]) }
      end
    end
  end
end
