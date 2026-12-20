module Evm
  # A JSON-RPC client for one chain's node. Errors the node gives back are
  # Evm::RpcError, with its code and message; a node that cannot be reached
  # is Evm::Error.
  class Rpc
    class RpcError < Evm::Error
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    def initialize(url)
      @uri = URI(url)
      raise ArgumentError, "an RPC node is an https URL" unless @uri.is_a?(URI::HTTPS)
    end

    def call(method, *params)
      request = Net::HTTP::Post.new(@uri)
      request["Content-Type"] = "application/json"
      request.body = { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json
      response = Net::HTTP.start(@uri.host, @uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |http| http.request(request) }
      raise Evm::Error, "#{method}: the node answered HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      body = JSON.parse(response.body)
      raise RpcError.new(body.dig("error", "code"), "#{method}: #{body.dig('error', 'message')}") if body["error"]

      body["result"]
    rescue JSON::ParserError
      raise Evm::Error, "#{method}: the node's answer was not JSON"
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
      raise Evm::Error, "#{method}: #{e.class.name.demodulize} reaching the node"
    end

    def integer(method, *params)
      Integer(call(method, *params), 16)
    end

    # A view call's result as an integer (balanceOf, decimals).
    def read(to, data)
      Integer(call("eth_call", { to: to, data: Evm.hex(data) }, "latest"), 16)
    end
  end
end
