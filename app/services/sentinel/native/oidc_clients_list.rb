module Sentinel
  module Native
    # oidc.clients (OIDC.md): what signs in through the household's provider.
    class OidcClientsList < OidcClientHandler
      CAPABILITY = {
        "name" => "oidc.clients",
        "description" => "List the apps that sign people in through the household's OIDC provider (Pocket ID): each client's id, " \
                         "name, callbacks, who may sign in, and how many secrets it has, never a secret itself; and the groups " \
                         "a client can be limited to. Returns { clients, groups }.",
        "kind" => "read",
        "realm" => "personal",
        "input_schema" => { "type" => "object", "properties" => {}, "additionalProperties" => false }
      }.freeze

      def call = answer(&:list)
    end
  end
end
