# A request a plugin installation signed with its own key (HOB_PLUGIN_KEY;
# PluginSignature): no bearer key, and no clearance of its own. Sets @plugin,
# or answers 401 (it does not verify, or there is no such installation) or
# 403 (it is quarantined, or has never signed its manifest).
#
# One that does not verify says nothing about the installation it names
# (anyone can send one), so it is logged and never touches that row. A
# controller that includes this rate-limits by address.
module SignedByPlugin
  extend ActiveSupport::Concern

  included do
    skip_before_action :authenticate!, :gate_agents!
    skip_around_action :with_clearance
    # What is signed: PluginSignature's context for this endpoint.
    class_attribute :signed_context, instance_accessor: false
  end

  private

  def verify_plugin!
    namespace = request.headers["X-Hob-Installation"].to_s
    plugin = Plugin.includes(:principal).find_by(namespace: namespace)
    key = plugin && PluginSignature.verify_request(request.headers["X-Hob-Signature"], context: self.class.signed_context,
                                                   keys: plugin.accepted_keys, namespace: namespace, body: request.raw_post.to_s)
    if key.nil?
      Rails.logger.warn("plugins: #{self.class.signed_context} for #{namespace.inspect} from #{request.remote_ip} did not verify")
      return render json: { error: "signature does not verify" }, status: :unauthorized
    end
    return render json: { error: "#{namespace} is quarantined" }, status: :forbidden if plugin.quarantined?
    unless plugin.signed?
      return render json: { error: "#{namespace} has never signed its manifest: a person refreshes it" }, status: :forbidden
    end

    @plugin = plugin
  end
end
