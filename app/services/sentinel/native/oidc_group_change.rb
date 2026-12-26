module Sentinel
  module Native
    # oidc.group.change (OIDC.md): who is in a group. A person always
    # confirms.
    class OidcGroupChange < OidcGroupHandler
      CAPABILITY = {
        "name" => "oidc.group.change",
        "description" => "Ask to add people to a group at the household's OIDC provider (Pocket ID), or take them out: it changes " \
                         "who can sign in to every app limited to that group (see oidc.groups). A person always confirms this. " \
                         "A group that lets people into hob itself is refused. Returns { group, added, removed }.",
        "kind" => "act",
        "realm" => "personal",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "group" => GROUP, "reason" => REASON,
            "add" => PEOPLE.merge("description" => "Usernames to add"),
            "remove" => PEOPLE.merge("description" => "Usernames to take out")
          },
          "required" => %w[group],
          "additionalProperties" => false
        }
      }.freeze

      def call
        answer { |groups| groups.change(name: require_argument(:group), add: arguments["add"], remove: arguments["remove"]) }
      end
    end
  end
end
