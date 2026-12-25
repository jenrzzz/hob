module Sentinel
  module Native
    # oidc.client.rotate (OIDC.md): a new secret for an app's client. A
    # person always confirms.
    class OidcClientRotate < OidcClientHandler
      CAPABILITY = {
        "name" => "oidc.client.rotate",
        "description" => "Ask to replace the secret an app signs people in with: makes a new one at the household's OIDC provider, " \
                         "sets it on the app in Coolify, restarts the app, and deletes the client's older secrets, wherever else " \
                         "they are used. A person always confirms this. The secret is never returned. " \
                         "Returns { client, app, env, deleted_secrets, restarted }.",
        "kind" => "act",
        "realm" => "personal",
        "requires_person" => true,
        "input_schema" => {
          "type" => "object",
          "properties" => { "client" => CLIENT, "app" => APP, "env_prefix" => PREFIX, "reason" => REASON },
          "required" => %w[client app env_prefix],
          "additionalProperties" => false
        }
      }.freeze

      def call
        answer do |clients|
          clients.rotate(id: require_argument(:client), app: require_argument(:app), env_prefix: require_argument(:env_prefix))
        end
      end
    end
  end
end
