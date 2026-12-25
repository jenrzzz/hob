# The forge's missions as a person looks them up, on /admin/forge and in the
# app: capabilities built from petitions, upkeep, commissions. Read at the
# person's clearance: a mission above it, or its sessions, is not there.
module ForgeWork
  KINDS = { "forge.capability" => "capability", "forge.upkeep" => "upkeep", "forge.commission" => "commission" }.freeze

  module_function

  def missions(kind: nil, status: nil)
    scope = Mission.where("payload->>'kind' LIKE 'forge.%'")
    scope = scope.where("payload->>'kind' = ?", KINDS.key(kind)) if KINDS.value?(kind)
    scope = scope.where(status: status) if Mission::STATUSES.include?(status)
    scope
  end

  def forge?(mission) = mission.payload.to_h["kind"].to_s.start_with?("forge.")

  def kind(mission)
    KINDS.fetch(mission.payload["kind"], mission.payload["kind"].to_s)
  end

  # How long the mission was held, for one that has been leased.
  def seconds(mission)
    return nil if mission.leased_at.nil?

    ((mission.settled? ? mission.updated_at : Time.current) - mission.leased_at).to_i
  end

  # What it reported spending.
  def cost(mission)
    mission.result.is_a?(Hash) ? mission.result["cost"] : nil
  end

  # -> [its sessions without their bodies, the one to open first]
  def sessions(mission)
    all = mission.trajectories.in_order.select(:id, :mission_id, :session, :path, :lines, :bytes, :attempt, :created_at).to_a
    [ all, all.reject(&:side?).last || all.last ]
  end

  def session_name(trajectory)
    trajectory.side? ? trajectory.path.split("/").last.delete_suffix(".jsonl") : "session #{trajectory.session.first(8)}"
  end

  def filename(trajectory) = "#{trajectory.mission_id}-#{trajectory.path.tr('/', '-')}"
end
