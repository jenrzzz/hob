module Admin
  # What the forge has been building and how (SENTINEL.md, "Trajectories"):
  # its missions, newest first, and for any one of them the brief, the
  # report, and what Claude Code did, step by step. Read at the person's
  # clearance: a mission above it, or its sessions, is not there.
  class ForgeController < BaseController
    PER_PAGE = 40
    KINDS = ForgeWork::KINDS

    helper_method :kind_of, :duration_of, :clip, :headline

    def index
      @page = [ params[:page].to_i, 1 ].max
      scope = ForgeWork.missions(kind: params[:kind], status: params[:status])
      rows = scope.order(created_at: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      @more = rows.size > PER_PAGE
      @missions = rows.first(PER_PAGE)
      @sessions = MissionTrajectory.where(mission_id: @missions.map(&:id)).group(:mission_id).count
    end

    def show
      @mission = forge_mission
      @trajectories, first = ForgeWork.sessions(@mission)
      chosen = @trajectories.find { |t| t.id == params[:session] } || first
      return if chosen.nil?

      @trajectory = @mission.trajectories.find(chosen.id)
      @steps, @skipped = Trajectories.steps(@trajectory.jsonl)
    end

    # The session file as Claude Code wrote it.
    def raw
      trajectory = forge_mission.trajectories.find(params[:trajectory])
      send_data trajectory.jsonl, filename: ForgeWork.filename(trajectory), type: "application/x-ndjson", disposition: "attachment"
    end

    private

    def forge_mission
      ForgeWork.missions.find(params[:id])
    end

    def kind_of(mission)
      ForgeWork.kind(mission)
    end

    # How long the mission was held, for one that has been leased.
    def duration_of(mission)
      seconds = ForgeWork.seconds(mission) or return
      seconds < 90 ? "#{seconds}s" : "#{(seconds / 60.0).round}m"
    end

    def clip(text, limit = Trajectories::CLIP)
      Trajectories.clip(text, limit)
    end

    def headline(step)
      Trajectories.headline(step)
    end
  end
end
