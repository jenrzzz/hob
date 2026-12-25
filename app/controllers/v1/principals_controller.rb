module V1
  # Everyone who holds hob keys, and their keys, for a person's phone, as
  # /admin/principals has it. A key taken from the phone must not make more
  # of itself or undo a freeze, so all of it but reading and revoking needs a
  # fresh passkey; revoking only ever takes away, and may be urgent.
  #
  # GET  /v1/principals
  # POST /v1/principals { name, kind, max_clearance }        fresh passkey
  # POST /v1/principals/:id/unfreeze                          fresh passkey
  # POST /v1/principals/:id/delete                            fresh passkey; only one never used
  # POST /v1/principals/:id/keys { surface, clearance }       fresh passkey → { token }, shown once
  # POST /v1/keys/:id/rotate                                  fresh passkey → { token }, shown once
  # POST /v1/keys/:id/revoke
  class PrincipalsController < ApplicationController
    before_action :require_trusted!
    before_action :require_elevated!, except: %i[index revoke]

    def index
      realms = Realm.order(:rank).pluck(:slug)
      render json: { principals: Principal.includes(:api_keys).order(:kind, :name).map { |p| principal_json(p) }, realms: realms, kinds: Principal::KINDS }
    end

    def create
      principal = Principal.new(params.permit(:name, :kind, :max_clearance))
      Realm.rank_of(principal.max_clearance) if principal.max_clearance.present?
      return render json: { error: principal.errors.full_messages.to_sentence }, status: :unprocessable_entity unless principal.save

      log("added #{principal.kind} #{principal.name}")
      render json: principal_json(principal), status: :created
    rescue ArgumentError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    # A person's explicit review after a failed spot-check froze an agent
    # (SENTINEL.md, "Trust consequences").
    def unfreeze
      principal = Principal.find(params[:id])
      principal.unfreeze_capabilities!
      log("unfroze #{principal.name}")
      render json: principal_json(principal)
    end

    def delete
      principal = Principal.find(params[:id])
      principal.delete_unused!
      log("deleted #{principal.kind} #{principal.name}")
      head :no_content
    rescue Principal::InUse => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def mint
      principal = Principal.find(params[:id])
      clearance = params[:clearance].presence || principal.max_clearance
      Realm.rank_of(clearance)
      surface = params[:surface].to_s.strip
      render_token(principal, surface, clearance, ApiKey.issue!(principal: principal, surface: surface, default_clearance: clearance), rotated: 0)
    rescue ArgumentError, ActiveRecord::RecordInvalid => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def rotate
      key = ApiKey.find(params[:id])
      # Every key of that surface goes, so this would cut off the app that asked.
      if key.principal_id == Current.principal.id && key.surface == Current.api_key.surface
        return render json: { error: "that is this app's own key; sign in again from Settings to replace it" }, status: :unprocessable_entity
      end

      token, rotated = ApiKey.rotate!(principal: key.principal, surface: key.surface, default_clearance: key.default_clearance)
      render_token(key.principal, key.surface, key.default_clearance, token, rotated: rotated)
    end

    def revoke
      key = ApiKey.find(params[:id])
      key.destroy!
      log("revoked #{key.principal.name}'s #{key.surface} key")
      head :no_content
    end

    private

    def principal_json(principal)
      { id: principal.id, name: principal.name, kind: principal.kind, max_clearance: principal.max_clearance, signs_in: principal.oidc_subject.present?,
        frozen_at: principal.capabilities_frozen_at, freeze_reason: principal.capabilities_freeze_reason,
        keys: principal.api_keys.sort_by { |k| [ k.surface, k.created_at ] }.map { |k| key_json(k) } }.compact
    end

    # `asks` only when the key asks for more than its principal may have.
    def key_json(key)
      { id: key.id, surface: key.surface, clearance: key.clearance, asks: (key.default_clearance if key.default_clearance != key.clearance),
        created_at: key.created_at, last_used_at: key.last_used_at, current: key.id == Current.api_key.id }.compact
    end

    def render_token(principal, surface, clearance, token, rotated:)
      log("minted a #{surface} key for #{principal.name} (rotated #{rotated})")
      response.headers["Cache-Control"] = "no-store"
      render json: { token: token, principal: principal.name, surface: surface, clearance: clearance, rotated: rotated }, status: :created
    end

    def log(what) = Rails.logger.info("keys: #{Current.principal.name} #{what} from #{Current.surface}")
  end
end
