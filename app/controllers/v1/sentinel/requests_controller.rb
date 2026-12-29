module V1
  module Sentinel
    # The door for external agents.
    #
    # POST /v1/sentinel/requests { capability, arguments, reason?, mission?,
    #   user_authorization?: { quote, quoted_at, context, interpretation, action_ref } }
    #   → 201 the request: status completed|denied|pending|executing|failed,
    #     with result or rationale. Decided inline; pending means a person
    #     has to look. A completed request whose handler returned images (a
    #     console's screen) carries them here as images: [{ data, mimeType }],
    #     once: they are not stored, and a later GET has none. user_authorization (SENTINEL.md, "User-authorization
    #     claims") only ever matters to a `confirm`-effect rule, and only from
    #     a known agent with a fresh, complete quote — otherwise it is logged
    #     and ignored, same as not sending one.
    # GET  /v1/sentinel/requests/:id?wait=25   poll (or long-poll) for the outcome
    #   A person's read of one also carries what deciding it takes: context
    #   (Sentinel::DecisionContext.card), grant, claim, usage and related.
    # GET  /v1/sentinel/requests/:id/media/:index  one file its context lists, the bytes  people only
    # GET  /v1/sentinel/requests?status=&agent=&days=  agents see their own; people see all.
    #   days widens the window beyond the default most-recent-100 cap, for history.
    # POST /v1/sentinel/requests/:id/decide { decision: allow|deny, rationale, fabricated? }  people only
    #   fabricated: true with deny, on a spot-checked claim, says the person
    #   never said the quoted message, and the agent freezes. Deny alone doesn't.
    # POST /v1/sentinel/requests/:id/recall { rationale? }  people only
    #   A released request (SENTINEL.md, "Releases") should not have gone out:
    #   what it put up comes down, and its grant's releases wait for a person.
    #   A person's read of a released request has `release` and `can_recall`.
    class RequestsController < ApplicationController
      self.agent_actions = %i[index show create]

      before_action :require_trusted!, only: %i[decide media recall]

      def create
        request_row = ::Sentinel.submit!(
          agent: Current.principal, capability: params.require(:capability), arguments: hash_param(:arguments) || {},
          reason: params[:reason].presence, on_mission: params[:mission].presence,
          user_authorization: user_authorization_param
        )
        render json: serialize(request_row).merge(images: request_row.images.presence).compact, status: :created
      end

      def show
        row = scope.find(params[:id])
        if params[:wait].present? && !row.settled?
          long_poll(params[:wait]) { row.reload.settled? }
        end
        render json: serialize(row).merge(detail(row))
      end

      def index
        rows = scope.recent.includes(:capability, :principal)
        rows = rows.where(status: params[:status]) if params[:status].present?
        rows = rows.where(principal: Principal.find_by!(name: params[:agent])) if params[:agent].present?
        rows = rows.since(params[:days].to_i.days.ago) if params[:days].present?
        rows = rows.limit(100) unless params[:days].present?
        render json: rows.map { |r| serialize(r) }
      end

      def decide
        row = ::Sentinel.decide!(SentinelRequest.find(params[:id]), decision: params.require(:decision),
                                 decider: Current.principal, rationale: params[:rationale].presence,
                                 fabricated: ActiveModel::Type::Boolean.new.cast(params[:fabricated]) || false)
        render json: serialize(row).merge(detail(row))
      end

      def recall
        row = ::Sentinel::Release.recall!(SentinelRequest.find(params[:id]), by: Current.principal, rationale: params[:rationale].presence)
        render json: serialize(row).merge(detail(row))
      end

      # Only a file the request itself carries or names, and only a type the
      # app draws or plays; the agent chose the bytes.
      def media
        file = ::Sentinel::DecisionContext.media(SentinelRequest.find(params[:id]), params[:index].to_i)
        raise ActiveRecord::RecordNotFound if file.nil?

        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Cache-Control"] = "no-store"
        send_data file[:bytes], type: file[:media_type], disposition: "attachment"
      end

      private

      # An object goes through as a hash; anything else (a bare string) goes
      # through as itself, for Claims::Intake to log as rejected.
      def user_authorization_param
        value = params[:user_authorization]
        value.respond_to?(:permit!) ? hash_param(:user_authorization) : value.presence
      end

      def scope
        Current.principal.agent? ? Current.principal.sentinel_requests : SentinelRequest.all
      end

      # What a person's screen shows beside the request; an agent never sees it.
      def detail(row)
        return {} if Current.principal.agent?

        grant = row.held_grant
        claim = row.authorization_claim
        {
          surface: row.surface, context: ::Sentinel::DecisionContext.card(row), usage: UsageEvent.spent_on(row.ref),
          release: row.release.presence, can_recall: (::Sentinel::Release.recallable?(row) if row.released?),
          grant: grant && { id: grant.id, effect: grant.effect, guidance: grant.guidance, bounds: grant.bounds,
                            release: grant.release.presence }.compact,
          claim: claim && { quote: claim.quote, status: claim.status, spot_checked: claim.spot_checked? },
          related: row.related.includes(:decider).limit(10).map do |other|
            { id: other.id, reason: other.reason, status: other.status, decided_by: other.decider&.name || other.decided_by, created_at: other.created_at }.compact
          end
        }.compact
      end

      def serialize(row)
        {
          id: row.id, agent: row.principal.name, capability: row.capability.name, arguments: row.arguments,
          reason: row.reason, realm: row.realm, status: row.status,
          decision: row.decision, decided_by: row.decided_by, rationale: row.rationale,
          decider: row.decider&.name, review: row.review.presence, result: row.result, error: row.error,
          mission: row.mission_id, on_mission: row.on_mission_id,
          created_at: row.created_at, decided_at: row.decided_at, executed_at: row.executed_at
        }.compact
      end
    end
  end
end
