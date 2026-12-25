module V1
  # What a herald key may do and whom it may see (HeraldKeys), from a
  # person's phone.
  #
  # GET  /v1/herald_keys             the heralds, and recent changes
  # GET  /v1/herald_keys/:backend    its keys as herald has them now
  # POST /v1/herald_keys { backend, key_name, permissions, chats, handles, unscoped, rationale }   fresh passkey
  #
  # `chats` and `handles` are one per line, and replace the whole scope.
  class HeraldKeysController < ApplicationController
    before_action :require_trusted!
    before_action :require_elevated!, only: :update
    rescue_from(::HeraldKeys::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }

    def index
      render json: { heralds: ::HeraldKeys.backends.pluck(:name), history: ::HeraldKeys.history.map { |c| change_json(c) } }
    end

    def show
      render json: { keys: ::HeraldKeys.list(params[:backend]).map { |k| key_json(k) } }
    end

    def update
      change = ::HeraldKeys.change!(backend: params[:backend], key_name: params[:key_name], permissions: params[:permissions], chats: params[:chats],
                                    handles: params[:handles], unscoped: params[:unscoped] == true, rationale: params[:rationale], by: Current.principal)
      render json: change_json(change)
    end

    private

    def key_json(key)
      { name: key["name"], permissions: Array(key["permissions"]), chats: Array(key.dig("scope", "chats")), handles: Array(key.dig("scope", "handles")),
        unscoped: key["scope"].blank?, changed_at: key["updated_at"] || key["created_at"] }.compact
    end

    def change_json(change)
      { id: change.id, at: change.created_at, where: change.text_backend&.name, key_name: change.key_name, by: change.decider&.name,
        before: (::HeraldKeys.describe(change.key_before) if change.key_before), after: ::HeraldKeys.describe(change.key_after),
        rationale: change.rationale }.compact
    end
  end
end
