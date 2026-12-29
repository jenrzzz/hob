module V1
  # The household's displays (DISPLAY.md), for a person's key: where each
  # is and who can see it. The audience is told to whoever reads what an
  # agent would release onto it (SENTINEL.md, "Releases").
  #
  # GET   /v1/displays          → [{ id, name, model, roles, realm, status, owner, audience?, released_to_by: [{ grant, agent, capability }] }]
  # PATCH /v1/displays/:id      { audience }   blank clears it
  class DisplaysController < ApplicationController
    before_action :require_trusted!

    rescue_from(Displays::Error) { |e| render json: { error: e.message }, status: :unprocessable_entity }

    def index
      reach = SentinelPolicy.where.not(release: {}).includes(:principal).to_a
      render json: Display.live.order(:name).map { |display| serialize(display, reach) }
    end

    def update
      display = Display.find(params[:id])
      Displays.set_audience!(display, params[:audience])
      render json: serialize(display, SentinelPolicy.where.not(release: {}).includes(:principal).to_a)
    end

    private

    def serialize(display, reach)
      { id: display.id, name: display.label, model: display.model, roles: display.roles, realm: display.realm, status: display.status,
        owner: display.owner&.name, audience: display.config["audience"].presence,
        released_to_by: reach.select { |rule| Realm.rank_of(rule.release["down_to"]) <= display.realm_rank }
                             .map { |rule| { grant: rule.id, agent: rule.principal.name, capability: rule.capability } } }.compact
    end
  end
end
