module Sentinel
  module Native
    # oidc.groups (OIDC.md): who is in what, and what that lets them into.
    class OidcGroupsList < OidcGroupHandler
      CAPABILITY = {
        "name" => "oidc.groups",
        "description" => "List the groups at the household's OIDC provider (Pocket ID), with who is in each and which apps it lets " \
                         "them into, and the people who have accounts there. Returns { groups, people }; hobs_own marks a group " \
                         "that lets people into hob itself, which can't be changed from here.",
        "kind" => "read",
        "realm" => "personal",
        "input_schema" => { "type" => "object", "properties" => {}, "additionalProperties" => false }
      }.freeze

      def call = answer(&:list)
    end
  end
end
