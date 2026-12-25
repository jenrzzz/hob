module V1
  # Where a gofer browsing key may go (GoferKeys), from a person's phone.
  #
  # GET  /v1/gofer_keys                    the gofer browsers, and recent changes
  # GET  /v1/gofer_keys/current?browser=   the key that browser uses, as gofer has it
  # POST /v1/gofer_keys { browser, key_name, domains, unrestricted, rationale }   fresh passkey
  #
  # `domains` is one per line, and replaces the whole list.
  class GoferKeysController < ApplicationController
    before_action :require_trusted!
    before_action :require_elevated!, only: :update
    rescue_from(::GoferKeys::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }

    def index
      render json: { browsers: ::GoferKeys.browsers.pluck(:name), history: ::GoferKeys.history.map { |c| change_json(c) } }
    end

    def current
      render json: ::GoferKeys.current(params[:browser]).slice("name", "domains")
    end

    def update
      change = ::GoferKeys.change!(browser: params[:browser], key_name: params[:key_name], domains: params[:domains],
                                   unrestricted: params[:unrestricted] == true, rationale: params[:rationale], by: Current.principal)
      render json: change_json(change)
    end

    private

    # No `before` the first time hob touches a key: gofer can't say.
    def change_json(change)
      { id: change.id, at: change.created_at, where: change.browser.name, key_name: change.key_name, by: change.decider&.name,
        before: (::GoferKeys.describe(change.domains_before) unless change.domains_before.nil?), after: ::GoferKeys.describe(change.domains_after),
        rationale: change.rationale }.compact
    end
  end
end
