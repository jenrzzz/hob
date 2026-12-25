module V1
  # What the forge has been building and how (SENTINEL.md, "Trajectories"),
  # for a person's phone, as /admin/forge has it.
  #
  # GET /v1/forge?kind=&status=&before=       missions, newest first
  # GET /v1/forge/:id                         its brief, its report, its sessions
  # GET /v1/forge/:id/sessions/:session?from= what Claude Code did, STEPS at a time
  # GET /v1/forge/:id/sessions/:session/raw   the session file as it was written
  class ForgeController < ApplicationController
    PER_PAGE = 40
    STEPS = 100

    before_action :require_trusted!

    def index
      missions, following = Keyset.page(ForgeWork.missions(kind: params[:kind], status: params[:status]), before: params[:before], limit: PER_PAGE)
      sessions = MissionTrajectory.where(mission_id: missions.map(&:id)).group(:mission_id).count
      render json: { missions: missions.map { |m| mission_json(m).merge(sessions: sessions[m.id].to_i) }, next: following,
                     kinds: ForgeWork::KINDS.values, statuses: Mission::STATUSES }.compact
    end

    def show
      sessions, first = ForgeWork.sessions(mission)
      report = mission.result if mission.result.is_a?(Hash)
      render json: mission_json(mission).merge(
        realm: mission.realm, attempts: mission.attempts, created_by: mission.created_by&.name, leased_at: mission.leased_at, error: mission.error.presence,
        summary: report&.dig("summary").presence, links: %w[pull_request url].filter_map { |key| report&.dig(key) }.select { |u| u.to_s.start_with?("https://") }.uniq,
        report: report&.except("summary").presence, payload: mission.payload, first_session: first&.id,
        sessions: sessions.map { |t| { id: t.id, name: ForgeWork.session_name(t), side: t.side?, attempt: t.attempt, lines: t.lines, bytes: t.bytes } }
      ).compact
    end

    def steps
      steps, skipped = Trajectories.steps(trajectory.jsonl)
      from = [ params[:from].to_i, 0 ].max
      shown = steps[from, STEPS] || []
      render json: { steps: shown.each_with_index.map { |step, i| step_json(step, from + i) }, total: steps.size, skipped: skipped,
                     next: (from + STEPS if steps.size > from + STEPS) }.compact
    end

    def raw
      send_data trajectory.jsonl, filename: ForgeWork.filename(trajectory), type: "application/x-ndjson", disposition: "attachment"
    end

    private

    def mission = @mission ||= ForgeWork.missions.find(params[:id])
    def trajectory = @trajectory ||= mission.trajectories.find(params[:session])

    def mission_json(mission)
      { id: mission.id, title: mission.title, kind: ForgeWork.kind(mission), status: mission.status, created_at: mission.created_at,
        seconds: ForgeWork.seconds(mission), cost: ForgeWork.cost(mission)&.to_f }.compact
    end

    # Long text is cut; `more` says by how many characters.
    def step_json(step, index)
      json = { index: index, kind: step.kind, side: step.side ? true : false, name: step.name }
      if step.kind == :tool
        result, more = Trajectories.clip(step.result) unless step.result.nil?
        json.merge!(headline: Trajectories.headline(step), input: Trajectories.clip_values(step.input), result: result, more: more, failed: step.failed ? true : false)
      else
        text, more = Trajectories.clip(step.text)
        json.merge!(text: text, more: more)
      end
      json.compact
    end
  end
end
