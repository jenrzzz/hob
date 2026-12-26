require "net/http"

class OidcClients
  # The slice of Pocket ID's admin API that clients need. `transport` is
  # anything that responds to call(method, path, body) → parsed JSON, or nil
  # for a 404; the default talks to POCKET_ID_URL (HOB_OIDC_ISSUER when that
  # is not set) with POCKET_ID_API_KEY, the provider's STATIC_API_KEY.
  #
  # These are v2's paths. v3 moves the admin API under /api/admin
  # (/api/oidc/clients becomes /api/admin/clients), so change them with it.
  class PocketId
    CLIENTS = "/api/oidc/clients".freeze
    GROUPS = "/api/user-groups".freeze
    USERS = "/api/users".freeze
    PAGE = 100 # the most it gives at once

    def self.from_env
      new(url: ENV["POCKET_ID_URL"].presence || ENV["HOB_OIDC_ISSUER"], key: ENV["POCKET_ID_API_KEY"])
    end

    def initialize(url: nil, key: nil, transport: nil)
      @transport = transport || Transport.new(url: url, key: key)
    end

    def clients = all(CLIENTS)
    def groups = all(GROUPS)
    def users = all(USERS)
    def group(id) = @transport.call(:get, "#{GROUPS}/#{id}", nil)
    def create_group(fields) = written(:post, GROUPS, fields)
    def set_members(id, user_ids) = written(:put, "#{GROUPS}/#{id}/users", { "userIds" => user_ids })
    def client(id) = @transport.call(:get, "#{CLIENTS}/#{id}", nil)
    def create(fields) = written(:post, CLIENTS, fields)
    def update(id, fields) = written(:put, "#{CLIENTS}/#{id}", fields)
    def set_groups(id, group_ids) = written(:put, "#{CLIENTS}/#{id}/allowed-user-groups", { "userGroupIds" => group_ids })
    def secrets(id) = Array(@transport.call(:get, "#{CLIENTS}/#{id}/secrets", nil))
    def create_secret(id) = written(:post, "#{CLIENTS}/#{id}/secrets", {})
    # One already gone is what was asked for.
    def delete_secret(id, secret) = @transport.call(:delete, "#{CLIENTS}/#{id}/secrets/#{secret}", nil)

    private

    def written(method, path, body)
      @transport.call(method, path, body) or raise Error, "Pocket ID #{method.to_s.upcase} #{path}: HTTP 404"
    end

    def all(path)
      rows = []
      page = 1
      loop do
        answer = @transport.call(:get, "#{path}?pagination[page]=#{page}&pagination[limit]=#{PAGE}", nil)
        raise Error, "Pocket ID has no #{path} (is it still v2?)" if answer.nil?

        rows.concat(Array(answer["data"]))
        return rows if page >= answer.dig("pagination", "totalPages").to_i

        page += 1
      end
    end

    class Transport
      def initialize(url:, key:)
        raise Error, "POCKET_ID_API_KEY is not set here, so hob can't manage sign-in clients" if url.blank? || key.blank?

        @base = url.to_s.sub(%r{/+\z}, "")
        @key = key
      end

      def call(method, path, body)
        uri = URI("#{@base}#{path.gsub('[', '%5B').gsub(']', '%5D')}")
        request = ::Net::HTTP.const_get(method.to_s.capitalize).new(uri)
        request["X-API-Key"] = @key
        request["Accept"] = "application/json"
        if body
          request["Content-Type"] = "application/json"
          request.body = body.to_json
        end
        response = ::Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                     open_timeout: 10, read_timeout: 30) { |http| http.request(request) }
        return nil if response.code == "404"

        data = parse(response.body)
        return data if response.code.start_with?("2")

        raise Error, "Pocket ID #{method.to_s.upcase} #{uri.path}: HTTP #{response.code} #{data['error'] if data.is_a?(Hash)}".strip
      rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, ::Net::OpenTimeout, ::Net::ReadTimeout => e
        raise Error, "Pocket ID is unreachable at #{@base}: #{e.message}"
      end

      private

      def parse(body)
        JSON.parse(body.presence || "{}")
      rescue JSON::ParserError
        {}
      end
    end
  end
end
