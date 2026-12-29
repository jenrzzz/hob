module V1
  module Sentinel
    # The rules. People only.
    # GET    /v1/sentinel/policies?agent=
    # GET    /v1/sentinel/policies/:id        with history, every change to its scope or effect
    # POST   /v1/sentinel/policies { agent?, capability, effect, constraints?, limits?, guidance? }
    # PATCH  /v1/sentinel/policies/:id
    # POST   /v1/sentinel/policies/:id/revise { effect?, guidance?, constraints?, release?, rationale? }  one audited change
    #   release (SENTINEL.md, "Releases"): { down_to, default?, effect: review | confirm, guidance? }, or {} for none.
    #   Only revise takes it. A rule read on its own says which realms there are
    #   and which of its capabilities land somewhere (`lands`): none, and a release does nothing.
    # DELETE /v1/sentinel/policies/:id
    class PoliciesController < ApplicationController
      before_action :require_trusted!

      def index
        rules = SentinelPolicy.includes(:principal).order(:principal_id, :capability)
        rules = rules.where(principal: Principal.find_by!(name: params[:agent])) if params[:agent].present?
        render json: rules.map { |r| serialize(r) }
      end

      def show
        render json: detail(SentinelPolicy.find(params[:id]))
      end

      def create
        rule = SentinelPolicy.create!(policy_params)
        render json: serialize(rule), status: :created
      end

      # A guidance or constraints change writes through the audited path
      # (GuidanceChange) — the same one a petition's approval and the admin
      # UI use — so every change to a grant's scope is on the record no
      # matter which door it came through. Effect and limits are unaudited
      # config, as before.
      def update
        rule = SentinelPolicy.find(params[:id])
        attrs = policy_params
        scope = attrs.extract!(:guidance, :constraints)
        SentinelPolicy.transaction do
          rule.update!(attrs) if attrs.present?
          if scope.present?
            rule.update_scope!(**scope.symbolize_keys, source: "admin", decided_by: "human", decider: Current.principal,
                               rationale: params[:rationale].presence)
          end
        end
        render json: serialize(rule)
      end

      # A person editing a grant in the companion app, as /admin/grants does
      # it: effect, guidance and constraints as one change, all of it on the
      # record. What is left out stays.
      def revise
        rule = SentinelPolicy.find(params[:id])
        scope = policy_params.slice(:guidance, :constraints, :effect).symbolize_keys
        SentinelPolicy.transaction do
          rule.update_scope!(**scope, source: "admin", decided_by: "human", decider: Current.principal, rationale: params[:rationale].presence)
          if params.key?(:release)
            rule.set_release!(::Sentinel::Release.given(hash_param(:release)), decider: Current.principal, rationale: params[:rationale].presence)
          end
        end
        render json: detail(rule)
      end

      def destroy
        SentinelPolicy.find(params[:id]).destroy!
        head :no_content
      end

      private

      def policy_params
        params.permit(:capability, :effect, :guidance).to_h.tap do |h|
          h[:principal] = params[:agent].presence && Principal.find_by!(name: params[:agent]) if params.key?(:agent)
          h[:constraints] = hash_param(:constraints) || {} if params.key?(:constraints)
          h[:limits] = hash_param(:limits) || {} if params.key?(:limits)
        end
      end

      def detail(rule)
        history = rule.guidance_changes.recent.includes(:decider).limit(50).map do |change|
          entry = { id: change.id, source: change.source, petition: change.petition_id, by: change.decider&.name || change.decided_by,
                    rationale: change.rationale, created_at: change.created_at }.compact
          entry[:effect] = { old: change.old_effect, new: change.new_effect } if change.effect_changed?
          entry[:guidance] = { old: change.old_guidance, new: change.new_guidance } if change.guidance_changed?
          entry[:constraints] = { old: change.old_constraints, new: change.new_constraints } if change.constraints_changed?
          entry[:release] = { old: change.old_release, new: change.new_release } if change.release_changed?
          entry
        end
        serialize(rule).merge(history: history, realms: Realm.order(:rank).pluck(:slug), lands: ::Sentinel::Release.lands(rule))
      end

      def serialize(rule)
        { id: rule.id, agent: rule.principal&.name, capability: rule.capability, effect: rule.effect,
          constraints: rule.constraints, limits: rule.limits, guidance: rule.guidance, release: rule.release.presence, created_at: rule.created_at, updated_at: rule.updated_at }
      end
    end
  end
end
