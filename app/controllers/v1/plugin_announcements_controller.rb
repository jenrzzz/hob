module V1
  # A plugin installation asking hob to re-read its manifest (PLUGINS.md,
  # section 1): "my manifest changed", or "I have restarted with the
  # credentials you rotated". No bearer key: the installation's own key
  # (HOB_PLUGIN_KEY) signs the request (PluginSignature), and it reaches
  # this endpoint and nothing else, since it is not an ApiKey.
  #
  # POST /v1/plugins/announce
  #   X-Hob-Installation: <namespace>
  #   X-Hob-Signature: t=<unix seconds>,v1=<hex HMAC-SHA256(key, "hob-announce.v1\n<namespace>\n<t>\n<raw body>")>
  #   → 202 { queued }      a refresh is queued: now, or, within DEBOUNCE of
  #                         the last one, for when DEBOUNCE runs out
  #   → 401 { error }       the signature does not verify, or no such installation
  #   → 403 { error }       it has never signed its manifest, or is quarantined
  #
  # A ping that does not verify never touches the installation it names
  # (SignedByPlugin). The refresh itself verifies the manifest it reads, so
  # an announcement only ever authorizes a fetch.
  class PluginAnnouncementsController < ApplicationController
    include SignedByPlugin

    rate_limit to: 30, within: 1.minute
    before_action :verify_plugin!
    self.signed_context = PluginSignature::ANNOUNCE

    DEBOUNCE = 1.minute

    def create
      queue_refresh(@plugin)
      render json: { queued: true }, status: :accepted
    end

    private

    # At most one refresh per DEBOUNCE, and none lost. announced_at is when
    # the latest refresh was queued to run: within DEBOUNCE of a past one,
    # a trailing refresh is queued for DEBOUNCE after it; if that one is
    # still to come, it will read whatever this announcement is about.
    # Each step is a conditional update, so racing announcements queue once.
    def queue_refresh(plugin)
      now = Time.current
      scope = Plugin.where(id: plugin.id)
      if scope.where("announced_at IS NULL OR announced_at < ?", now - DEBOUNCE).update_all(announced_at: now).positive?
        return PluginRefreshJob.perform_later(plugin.namespace)
      end

      last = scope.pick(:announced_at)
      return if last.nil? || last > now

      trailing = last + DEBOUNCE
      return unless scope.where(announced_at: last).update_all(announced_at: trailing).positive?

      PluginRefreshJob.set(wait_until: trailing).perform_later(plugin.namespace)
    end
  end
end
