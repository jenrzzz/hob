module Admin
  # Editing a gofer key's domain allowlist (GoferKeys). gofer has no endpoint
  # to read an arbitrary named key's domains, so the form starts blank unless
  # "load" prefills it from what a browser row's own bearer key can say about
  # itself (GET /v1/status — real prefill, when that's the key being edited,
  # not a guess).
  class GoferKeysController < BaseController
    def new
      @browsers = GoferKeys.browsers
      @history = GoferKeys.history
      @browser_name = params[:browser]
      @key_name = params[:key_name]
      @domains_raw = params[:domains]
      @unrestricted = params[:unrestricted].present?
      load_current! if params[:load].present? && @browser_name.present?
    end

    def update
      change = GoferKeys.change!(browser: params[:browser], key_name: params[:key_name], domains: params[:domains],
                                 unrestricted: params[:unrestricted].present?, rationale: params[:rationale], by: current_person)
      redirect_to admin_gofer_keys_path(browser: change.browser.name, key_name: change.key_name),
                  notice: "Updated #{change.key_name}'s domains on #{change.browser.name}: #{GoferKeys.describe(change.domains_after)}."
    rescue GoferKeys::Invalid => e
      back = { browser: params[:browser], key_name: params[:key_name], domains: params[:domains], unrestricted: params[:unrestricted].presence }
      redirect_to admin_gofer_keys_path(back), alert: e.message
    end

    private

    def load_current!
      key = GoferKeys.current(@browser_name)
      @key_name = key["name"]
      @domains_raw = Array(key["domains"]).join("\n")
    rescue GoferKeys::Invalid => e
      @load_error = e.message
    end
  end
end
