module Admin
  # Changing a herald key's permissions and scope (HeraldKeys). Unlike gofer,
  # herald can list its keys, so picking a herald shows them as herald has
  # them now and "edit" prefills the form from that.
  class HeraldKeysController < BaseController
    helper_method :describe_key

    def new
      @backends = HeraldKeys.backends
      @history = HeraldKeys.history
      @backend_name = params[:backend]
      @key_name = params[:key_name]
      @permissions = Array(params[:permissions])
      @chats_raw = params[:chats]
      @handles_raw = params[:handles]
      @unscoped = params[:unscoped].present?
      load_keys! if @backend_name.present?
    end

    def update
      change = HeraldKeys.change!(backend: params[:backend], key_name: params[:key_name], permissions: params[:permissions], chats: params[:chats],
                                  handles: params[:handles], unscoped: params[:unscoped].present?, rationale: params[:rationale], by: current_person)
      redirect_to admin_herald_keys_path(backend: change.text_backend.name),
                  notice: "Updated #{change.key_name} on #{change.text_backend.name}: #{describe_key(change.key_after)}."
    rescue HeraldKeys::Invalid => e
      back = { backend: params[:backend], key_name: params[:key_name], permissions: params[:permissions], chats: params[:chats],
               handles: params[:handles], unscoped: params[:unscoped].presence, edit: 1 }
      redirect_to admin_herald_keys_path(back), alert: e.message
    end

    private

    def describe_key(key) = HeraldKeys.describe(key)

    # The picked herald's keys as it has them now. An "edit" link prefills
    # the form from one of them; a bounced form keeps what was typed.
    def load_keys!
      @keys = HeraldKeys.list(@backend_name)
      prefill(@keys.find { |key| key["name"] == @key_name }) if params[:edit].blank?
    rescue HeraldKeys::Invalid => e
      @load_error = e.message
    end

    def prefill(key)
      return unless key

      @permissions = Array(key["permissions"])
      @chats_raw = Array(key.dig("scope", "chats")).join("\n")
      @handles_raw = Array(key.dig("scope", "handles")).join("\n")
      @unscoped = key["scope"].blank?
    end
  end
end
