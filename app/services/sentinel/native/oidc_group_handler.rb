module Sentinel
  module Native
    # What the oidc.group capabilities (OIDC.md) share.
    class OidcGroupHandler < OidcClientHandler
      GROUP = { "type" => "string", "description" => "The group's name, e.g. household: a-z, 0-9, dash" }.freeze
      PEOPLE = { "type" => "array", "items" => { "type" => "string" }, "minItems" => 1 }.freeze

      # Tests put a service with a fake transport here.
      mattr_accessor :groups

      private

      def service = OidcGroupHandler.groups || ::OidcGroups.new
    end
  end
end
