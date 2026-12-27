module V1
  # News from a surface for an agent (SENTINEL.md, "News from a surface";
  # SurfaceMessages), signed with the installation's own key (SignedByPlugin).
  #
  # POST /v1/plugins/messages   { "to": "meluzina", "body": "...", "ref": "mirror/41" }
  #   X-Hob-Installation: <namespace>
  #   X-Hob-Signature: t=<unix seconds>,v1=<hex HMAC-SHA256(key, "hob-message.v1\n<namespace>\n<t>\n<raw body>")>
  #   → 201 { id, to, delivered_at, wakes }   `wakes`: a persona will be woken to read it
  #   → 200 { ..., repeat: true }             this ref was delivered before; nothing was done
  #   → 401 / 403 { error }                   it does not verify, or a person has not let it
  #   → 422 { error }                         the message is not one
  #   → 429 { error }                         it has sent this agent its hour's or day's worth
  class PluginMessagesController < ApplicationController
    include SignedByPlugin

    rate_limit to: 30, within: 1.minute
    before_action :verify_plugin!
    self.signed_context = PluginSignature::MESSAGE

    def create
      receipt = SurfaceMessages.deliver!(plugin: @plugin, **message)
      sent = receipt.message
      Rails.logger.info("plugins: #{@plugin.namespace} told #{sent.recipient.name} #{sent.ref}#{' again' if receipt.repeat}")
      render json: { id: sent.id, to: sent.recipient.name, delivered_at: sent.created_at.utc.iso8601, wakes: receipt.wakes,
                     repeat: receipt.repeat || nil }.compact,
             status: receipt.repeat ? :ok : :created
    rescue SurfaceMessages::Refused => e
      status = case e
      when SurfaceMessages::NotAllowed then :forbidden
      when SurfaceMessages::TooMany then :too_many_requests
      else :unprocessable_entity
      end
      Rails.logger.warn("plugins: a message from #{@plugin.namespace} was refused: #{e.message}")
      render json: { error: e.message }, status: status
    end

    private

    # What was signed, read from the bytes that were.
    def message
      sent = JSON.parse(request.raw_post)
      raise SurfaceMessages::Refused, "the body must be a JSON object" unless sent.is_a?(Hash)

      { to: sent["to"], body: sent["body"], ref: sent["ref"] }
    rescue JSON::ParserError
      raise SurfaceMessages::Refused, "the body must be JSON"
    end
  end
end
