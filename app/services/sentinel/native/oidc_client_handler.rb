module Sentinel
  module Native
    # What the oidc.* capabilities (OIDC.md) share: the service, its schema
    # words, and its errors in the sentinel's terms.
    class OidcClientHandler < Base
      CLIENT = { "type" => "string", "description" => "The client's id, e.g. parlour: a-z, 0-9, dot, dash, underscore" }.freeze
      APP = { "type" => "string", "description" => "The app's name on Coolify, exactly (not its uuid)" }.freeze
      PREFIX = { "type" => "string", "description" => "What the app's variables start with: PARLOUR_OIDC sets PARLOUR_OIDC_ISSUER, " \
                                                      "PARLOUR_OIDC_CLIENT_ID, and PARLOUR_OIDC_CLIENT_SECRET" }.freeze
      REASON = { "type" => "string", "description" => "Why, for the person who decides" }.freeze

      # Tests put a service with fake transports here.
      mattr_accessor :clients

      private

      def service = OidcClientHandler.clients || ::OidcClients.new

      def answer
        known!
        yield(service).deep_stringify_keys
      rescue ::OidcClients::Error, ::Provision::Error => e
        raise Error, e.message
      end

      def known!
        known = self.class::CAPABILITY["input_schema"]["properties"].keys
        unknown = arguments.keys - known
        raise Error, "unknown argument #{unknown.join(', ')} (known: #{known.join(', ')})" if unknown.any?
      end
    end
  end
end
