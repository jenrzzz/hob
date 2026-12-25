# hob at a glance: what is waiting on a person, how the ward's watch is
# going, what the agents are doing and what it all cost. Read at the
# caller's clearance (RLS). The admin home page renders #read; the companion
# app takes #as_json.
class Dashboard
  PERIODS = { "Today" => "today", "7 days" => "7d", "30 days" => "30d" }.freeze

  def initialize(person:, surface:, now: Time.current)
    @person, @surface, @now = person, surface, now
  end

  # -> { name => value }, each an instance variable of the admin page.
  def read
    @read ||= waiting.merge(ward, missions, sentinel, usage, schedules, people)
  end

  def as_json(*)
    d = read
    { waiting: waiting_json(d), ward: ward_json(d), threats: d[:threats].map { |t| threat_json(t) }, usage: usage_json(d),
      sentinel: { statuses: d[:sentinel_day], top: d[:top_capabilities].map { |name, count| { capability: name, count: count } } },
      missions: missions_json(d), schedules: schedules_json(d), agents: d[:agents].map { |a| agent_json(a) },
      loops: { matched: d[:loops]["matched"], items: d[:loops]["loops"].map { |l| loop_json(l) } }, situation: situation_json(d),
      phones: d[:devices].map { |p| { person: p.principal.name, name: p.name.presence || p.platform, last_seen_at: p.last_seen_at }.compact },
      board: d[:board].map { |b| { id: b.id, sender: b.sender_agent.name, thread: b.thread_slug, body: b.body.truncate(300), created_at: b.created_at } },
      counts: d[:counts].map { |label, count| { label: label, count: count } } }
  end

  private

  def waiting
    { requests: SentinelRequest.pending.recent.includes(:capability, :principal).limit(5).to_a,
      requests_waiting: SentinelRequest.pending.count,
      petitions_waiting: Petition.where(status: %w[pending failed]).count,
      frozen: Principal.where.not(capabilities_frozen_at: nil).order(:name).to_a,
      proposals: WardThreat.open.select { |t| t.pending_proposals.any? } }
  end

  def ward
    { checks: WardCheck.order(:slug).to_a,
      findings: WardFinding.open.group(:level).count,
      acknowledged: WardFinding.acknowledged.count,
      worst_findings: WardFinding.open.by_severity.includes(:check).limit(5).to_a,
      threats: WardThreat.open.where.not(status: %w[not_exposed accepted_risk expired]).by_severity.limit(8).to_a,
      triage: WardRun.where.not(triage: nil).recent.first }
  end

  def missions
    { missions: Mission.group(:status).count,
      open_missions: Mission.open.includes(:assignee).order(priority: :desc, created_at: :asc).limit(8).to_a,
      failed_missions: Mission.where(status: "failed", updated_at: 7.days.ago..).includes(:assignee).order(updated_at: :desc).limit(5).to_a,
      agents: Principal.agents.includes(:api_keys).order(:name).to_a }
  end

  def sentinel
    { sentinel_day: SentinelRequest.where(created_at: 24.hours.ago..).group(:status).count,
      top_capabilities: SentinelRequest.where(created_at: 7.days.ago..).joins(:capability)
                                       .group("capabilities.name").order(Arel.sql("count(*) DESC")).limit(6).count }
  end

  def usage
    since = { "Today" => @now.beginning_of_day, "7 days" => 7.days.ago, "30 days" => 30.days.ago }
    { usage: since.transform_values { |from| UsageEvent.summarize(UsageEvent.since(from)) },
      models: UsageEvent.since(30.days.ago).group(:model).order(Arel.sql("count(*) DESC")).limit(6)
                        .pluck(:model, Arel.sql("count(*)"), Arel.sql("coalesce(sum(cost), 0)")),
      usage_errors: UsageEvent.since(24.hours.ago).where.not(status: "success").order(created_at: :desc).limit(5).to_a }
  end

  def schedules
    { schedules: Schedule.enabled.includes(:assignee).order(:next_fire_at).limit(6).to_a,
      skipping: Schedule.enabled.where.not(last_skipped_at: nil).where("last_fired_at IS NULL OR last_skipped_at > last_fired_at").includes(:assignee).to_a }
  end

  def people
    { loops: People.loops("limit" => 5),
      situation: Situation.get({}, requester: @person, surface: @surface, now: @now)["people"].first,
      board: BoardPost.order(created_at: :desc).includes(:sender_agent).limit(6).to_a,
      devices: Device.of_people.includes(:principal).order(last_seen_at: :desc).to_a,
      counts: {
        "People" => Person.live.count, "Conversations" => Conversation.chats.count, "Record collections" => RecordCollection.live.count,
        "Records" => Record.live.count, "Capabilities" => Capability.count, "Grants" => SentinelPolicy.count,
        "Schedules" => Schedule.enabled.count, "Principals" => Principal.count
      } }
  end

  # --- the app's shape --------------------------------------------------------

  def waiting_json(d)
    { requests: d[:requests_waiting], petitions: d[:petitions_waiting],
      proposals: d[:proposals].flat_map { |t| t.pending_proposals.map { |p| { threat: t.id, about: t.title, title: p["title"], tier: p["tier"] }.compact } },
      frozen: d[:frozen].map { |a| { id: a.id, name: a.name, since: a.capabilities_frozen_at, reason: a.capabilities_freeze_reason }.compact } }
  end

  def ward_json(d)
    { failing: d[:findings]["fail"].to_i, errors: d[:findings]["error"].to_i, warnings: d[:findings]["warn"].to_i, acknowledged: d[:acknowledged],
      stale: d[:checks].select(&:stale?).map(&:slug), headline: d[:triage]&.triage&.dig("headline"), run: d[:triage]&.id }.compact
  end

  def threat_json(threat)
    { id: threat.id, title: threat.title, severity: threat.assessed_severity || threat.claimed_severity, status: threat.status,
      exploited: threat.exploited ? true : false, updated_at: threat.updated_at }.compact
  end

  def usage_json(d)
    { periods: d[:usage].map do |label, u|
        { label: label, period: PERIODS.fetch(label), failed: u[:calls] - u[:by_status]["success"].to_i }.merge(u.slice(:calls, :input_tokens, :output_tokens, :cost, :priced))
      end,
      models: d[:models].map { |model, calls, cost| { model: model || "—", calls: calls, cost: cost.to_f } },
      errors: d[:usage_errors].map { |e| { id: e.id.to_s, status: e.status, model: e.model, surface: e.surface, error: e.error&.truncate(200), created_at: e.created_at }.compact } }
  end

  def missions_json(d)
    row = ->(m) { { id: m.id, title: m.title, assignee: m.assignee.name, status: m.status, attempts: m.attempts, error: m.error&.truncate(200), forge: ForgeWork.forge?(m) }.compact }
    { counts: d[:missions], open: d[:open_missions].map { |m| row.(m).merge(at: m.leased_at || m.created_at) },
      failed: d[:failed_missions].map { |m| row.(m).merge(at: m.updated_at) } }
  end

  def schedules_json(d)
    row = ->(s) { { id: s.id, name: s.name, assignee: s.assignee.name, next_fire_at: s.next_fire_at }.compact }
    { upcoming: d[:schedules].map(&row), skipping: d[:skipping].map(&row) }
  end

  def agent_json(agent)
    { id: agent.id, name: agent.name, clearance: agent.max_clearance, frozen: agent.capabilities_frozen?,
      last_seen_at: agent.api_keys.filter_map(&:last_used_at).max }.compact
  end

  def loop_json(row)
    { person: row.dig("person", "id"), who: row.dig("person", "display_name") || row.dig("group", "name"), kind: row["kind"],
      age_days: row["age_days"], summary: row["summary"].presence }.compact
  end

  def situation_json(d)
    state = d[:situation] or return { lines: [] }
    { day_part: state.dig("derived", "day_part"),
      lines: state["facets"].map { |f| Situation::Renderer.facet_line(f) } +
        state["topics"].first(3).map { |t| Situation::Renderer.topic_line(t, now: @now) } }.compact
  end
end
