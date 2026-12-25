module Sentinel
  module Native
    # oidc.client.provision (OIDC.md): give an app sign-in. A person always
    # confirms.
    class OidcClientProvision < OidcClientHandler
      CAPABILITY = {
        "name" => "oidc.client.provision",
        "description" => "Ask to give an app sign-in through the household's OIDC provider (Pocket ID): makes a confidential client " \
                         "with PKCE, sets its issuer, client id, and secret on the app in Coolify, and restarts the app. A person " \
                         "always confirms this. A new client needs callbacks and who may sign in: groups (see oidc.clients), or " \
                         "everyone: true. To change a client that exists, or finish one that failed part way, pass update: true; " \
                         "what you leave out stays as it is. The secret goes only to the app and is never returned. " \
                         "Returns { client, created, app, env, new_secret, restarted }.",
        "kind" => "act",
        "realm" => "personal",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => {
            "client" => CLIENT, "app" => APP, "env_prefix" => PREFIX, "reason" => REASON,
            "name" => { "type" => "string", "maxLength" => 50, "description" => "What people see when signing in; the client's id if not given" },
            "callbacks" => { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1,
                             "description" => "Exact redirect URLs: https, or http for localhost. No wildcards" },
            "groups" => { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1,
                          "description" => "Names of the groups that may sign in; they must already exist" },
            "everyone" => { "type" => "boolean", "description" => "Let everyone with an account sign in, instead of groups" },
            "update" => { "type" => "boolean", "description" => "Change a client that already exists" }
          },
          "required" => %w[client app env_prefix],
          "additionalProperties" => false
        }
      }.freeze

      def call
        answer do |clients|
          clients.provision(id: require_argument(:client), app: require_argument(:app), env_prefix: require_argument(:env_prefix),
                            name: arguments["name"], callbacks: arguments["callbacks"], groups: arguments["groups"],
                            everyone: arguments["everyone"], update: arguments["update"] == true)
        end
      end
    end
  end
end
