module Admin
  # What hob:sentinel:pending, :decide and :petition do from a terminal: the
  # requests and petitions waiting on a person, and deciding them.
  class SentinelController < BaseController
    helper_method :existing_grant, :records_context, :people_context, :mail_send_files_context, :ward_threat_context,
                  :cast_segment_context, :oidc_context, :history_filters

    HISTORY_PAGE = ::Sentinel::History::PAGE

    # What waits on a person, then the whole history below it, newest first,
    # a page at a time: `before` is the last row's cursor, and `rows=1`
    # answers with just the next page's rows for the page to append as it
    # scrolls.
    def index
      load_history
      return render(partial: "history_chunk", layout: false) if params[:rows].present?

      @requests = SentinelRequest.pending.recent.includes(:capability, :principal, :authorization_claim)
      @petitions = Petition.where(status: %w[pending failed]).recent.includes(:principal)
    end

    # One request, as the iOS app's RequestView shows it: what was asked,
    # who decided and why, what came of it; and here also the grant it was
    # asked under, what deciding it cost, and the agent's other asks of the
    # same capability.
    def show_request
      @request_row = SentinelRequest.includes(:capability, :principal, :decider, :authorization_claim).find(params[:id])
      @grant = @request_row.held_grant
      @usage = UsageEvent.spent_on(@request_row.ref)
      @related = @request_row.related.includes(:decider).limit(10)
    end

    def show_petition
      @petition = Petition.includes(:principal, :decider).find(params[:id])
      @grant = @petition.sentinel_policy_id && SentinelPolicy.find_by(id: @petition.sentinel_policy_id)
      @usage = UsageEvent.spent_on(@petition.ref)
    end

    # The rule this petition's own agent already holds for its recommended
    # capability, if any — so the decide form can show the current guidance
    # alongside the steward's recommendation and default the textarea to it.
    def existing_grant(petition) = petition.held_grant

    # What a person needs to see to decide each kind of held request.
    def records_context(request) = ::Sentinel::DecisionContext.records(request)
    def people_context(request) = ::Sentinel::DecisionContext.people(request)
    def ward_threat_context(request) = ::Sentinel::DecisionContext.ward_threat(request)
    def oidc_context(request) = ::Sentinel::DecisionContext.oidc(request)
    def mail_send_files_context(request) = ::Sentinel::DecisionContext.mail_send_files(request)
    def cast_segment_context(request) = ::Sentinel::DecisionContext.cast_segment(request)

    def decide_request
      row = ::Sentinel.decide!(SentinelRequest.find(params[:id]), decision: params.expect(:decision),
                               decider: current_person, rationale: params[:rationale].presence,
                               fabricated: params[:fabricated] == "1")
      redirect_back_or_to admin_sentinel_path, notice: "Request #{row.id} (#{row.capability.name} for #{row.principal.name}): #{row.status}." \
                                               "#{row.error.present? ? " #{row.error}" : ''}"
    rescue Gateway::Invalid, ActionController::ParameterMissing => e
      redirect_back_or_to admin_sentinel_path, alert: e.message
    end

    # A released request should not have gone out (SENTINEL.md, "Releases").
    def recall_request
      row = ::Sentinel::Release.recall!(SentinelRequest.find(params[:id]), by: current_person, rationale: params[:rationale].presence)
      redirect_to admin_sentinel_request_path(row), notice: "Recalled: took down #{row.release['taken_down'] || 'nothing'}. " \
                                                            "#{row.principal.name}'s releases with #{row.capability.name} now wait for a person."
    rescue Gateway::Invalid => e
      redirect_back_or_to admin_sentinel_path, alert: e.message
    end

    def decide_petition
      # The form comes with the proposed bounds filled in; ticked, they are not meant.
      unbounded = params[:unbounded] == "1"
      row = ::Sentinel.decide_petition!(
        Petition.find(params[:id]), decision: params.expect(:decision), decider: current_person,
        capability: params[:capability].presence, effect: params[:effect].presence,
        guidance: (params[:guidance].presence unless unbounded), constraints: (constraints_param unless unbounded),
        rationale: params[:rationale].presence, unbounded: unbounded
      )
      redirect_back_or_to admin_sentinel_path, notice: "Petition #{row.id} from #{row.principal.name}: #{row.status}" \
                                               "#{row.capability_name && " #{row.capability_name}"}#{row.effect && " at #{row.effect}"}." \
                                               "#{row.error.present? ? " #{row.error}" : ''}"
    rescue Gateway::Invalid, ActionController::ParameterMissing => e
      redirect_back_or_to admin_sentinel_path, alert: e.message
    end

    # The history's filters as given, for links that keep them.
    def history_filters
      params.permit(*::Sentinel::History::FILTERS).to_h.compact_blank.symbolize_keys
    end

    private

    def load_history
      page = ::Sentinel::History.new(history_filters, before: params[:before])
      @history = page.rows
      @history_next = page.next_cursor
      @history_agents = ::Sentinel::History.agents
      @history_capabilities = ::Sentinel::History.capabilities
      @history_statuses = ::Sentinel::History.statuses
    end

    # The petition form's constraints box: the whole object as JSON, or
    # blank to leave a held grant's constraints as they are.
    def constraints_param
      return nil if params[:constraints].blank?

      value = JSON.parse(params[:constraints])
      raise Gateway::Invalid, "constraints must be a JSON object of argument => rule" unless value.is_a?(Hash)

      value
    rescue JSON::ParserError => e
      raise Gateway::Invalid, "constraints is not JSON: #{e.message}"
    end
  end
end
