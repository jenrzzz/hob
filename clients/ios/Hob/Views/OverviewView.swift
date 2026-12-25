import SwiftUI

/// hob at a glance: what waits on you, the ward, the agents' work, what it
/// costs, and what is next.
struct OverviewView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var dashboard: Dashboard?
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if let dashboard { sections(dashboard) }
        }
        .overlay { if dashboard == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Overview")
        .refreshable { await load() }
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
    }

    @ViewBuilder
    private func sections(_ d: Dashboard) -> some View {
        waiting(d.waiting)
        ward(d.ward, d.threats)
        usage(d.usage)
        missions(d.missions)
        sentinel(d.sentinel)
        if !d.schedules.upcoming.isEmpty || !d.schedules.skipping.isEmpty { schedules(d.schedules) }
        if !d.agents.isEmpty { agents(d.agents) }
        if d.loops.matched > 0 { loops(d.loops) }
        situation(d.situation, d.phones)
        if !d.board.isEmpty { board(d.board) }
        Section("In all") {
            ForEach(d.counts) { LabeledContent($0.label, value: $0.count.formatted()) }
        }
    }

    private func waiting(_ waiting: Dashboard.Waiting) -> some View {
        Section("Waiting on you") {
            if waiting.total == 0 {
                Label("Nothing is waiting", systemImage: "checkmark.seal").foregroundStyle(.secondary)
            }
            if waiting.requests + waiting.petitions > 0 {
                Button { session.show(.inbox) } label: {
                    LabeledContent("Requests and petitions", value: (waiting.requests + waiting.petitions).formatted())
                }
                .tint(.primary)
            }
            ForEach(waiting.proposals, id: \.self) { proposal in
                NavigationLink(value: Route.wardThreat(proposal.threat)) {
                    row(proposal.title, "The ward proposes · \(proposal.about)")
                }
            }
            ForEach(waiting.frozen) { agent in
                NavigationLink(value: Route.principal(agent.id)) {
                    row("\(agent.name) is frozen", [ago(agent.since), agent.reason].compactMap { $0 }.joined(separator: " · "))
                }
            }
        }
    }

    private func ward(_ ward: Dashboard.Ward, _ threats: [Dashboard.Threat]) -> some View {
        Section("Ward") {
            Button { session.show(.ward) } label: {
                Stats(items: [("failing", ward.failing), ("errors", ward.errors), ("warnings", ward.warnings), ("acked", ward.acknowledged)])
            }
            .tint(.primary)
            if !ward.stale.isEmpty {
                Label("Overdue: \(ward.stale.joined(separator: ", "))", systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange)
            }
            if let headline = ward.headline {
                if let run = ward.run {
                    NavigationLink(value: Route.wardRun(run)) { Text(headline).font(.subheadline) }
                } else {
                    Text(headline).font(.subheadline)
                }
            }
            ForEach(threats) { threat in
                NavigationLink(value: Route.wardThreat(threat.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(threat.title)
                        HStack {
                            if let severity = threat.severity { SeverityBadge(severity: severity) }
                            Text([words(threat.status), threat.exploited ? "exploited" : nil, ago(threat.updatedAt)].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func usage(_ usage: Dashboard.Usage) -> some View {
        Section("Model usage") {
            ForEach(usage.periods) { period in
                NavigationLink(value: Route.usage(UsageQuery(period: period.period))) {
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent(period.label, value: Money.text(period.cost) + (period.priced ? "" : "+"))
                        Text([calls(period.calls), "\(compact(period.inputTokens)) in, \(compact(period.outputTokens)) out",
                              period.failed > 0 ? "\(period.failed.formatted()) failed" : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !usage.models.isEmpty {
                DisclosureGroup("By model, 30 days") {
                    ForEach(usage.models) { model in
                        NavigationLink(value: Route.usage(UsageQuery(period: "30d", filters: ["model": model.model == "—" ? "none" : model.model]))) {
                            LabeledContent {
                                Text(Money.text(model.cost))
                            } label: {
                                Text(model.model).font(.subheadline)
                                Text(calls(model.calls))
                            }
                        }
                    }
                }
            }
            if !usage.errors.isEmpty {
                DisclosureGroup("Failures, last 24 hours") {
                    ForEach(usage.errors) { failure in
                        NavigationLink(value: Route.usageCall(failure.id)) {
                            row([words(failure.status), failure.model].compactMap { $0 }.joined(separator: " · "),
                                [failure.surface, ago(failure.createdAt), failure.error].compactMap { $0 }.joined(separator: " · "))
                        }
                    }
                }
            }
        }
    }

    private func missions(_ missions: Dashboard.Missions) -> some View {
        Section("Missions") {
            Stats(items: [("queued", missions.counts["queued"] ?? 0), ("in hand", missions.counts["leased"] ?? 0), ("done", missions.counts["completed"] ?? 0)])
            ForEach(missions.open) { mission in
                missionRow(mission, [mission.status == "leased" ? "working" : "queued", mission.assignee, ago(mission.at),
                                     mission.attempts > 1 ? "try \(mission.attempts)" : nil])
            }
            if !missions.failed.isEmpty {
                DisclosureGroup("Failed this week") {
                    ForEach(missions.failed) { mission in
                        missionRow(mission, [mission.assignee, ago(mission.at), mission.error])
                    }
                }
            }
        }
    }

    /// The forge's missions have a page; the others are only what this says.
    @ViewBuilder
    private func missionRow(_ mission: Dashboard.Missions.Row, _ detail: [String?]) -> some View {
        let text = row(mission.title, detail.compactMap { $0 }.joined(separator: " · "))
        if mission.forge == true { NavigationLink(value: Route.forgeMission(mission.id)) { text } } else { text }
    }

    private func sentinel(_ sentinel: Dashboard.Sentinel) -> some View {
        Section("Sentinel, last 24 hours") {
            Stats(items: ["completed", "denied", "pending", "failed"].map { ($0, sentinel.statuses[$0] ?? 0) })
            if !sentinel.top.isEmpty {
                DisclosureGroup("Most asked, 7 days") {
                    ForEach(sentinel.top) { LabeledContent($0.capability, value: $0.count.formatted()).font(.subheadline) }
                }
            }
        }
    }

    private func schedules(_ schedules: Dashboard.Schedules) -> some View {
        Section("Coming up") {
            ForEach(schedules.skipping, id: \.self) { schedule in
                Label("\(schedule.name) is skipping: \(schedule.assignee) hasn't finished the last one", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            ForEach(schedules.upcoming, id: \.self) { schedule in
                row(schedule.name, [schedule.assignee, schedule.nextFireAt.map { $0 > .now ? ago($0) : "due" }].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    private func agents(_ agents: [Dashboard.Agent]) -> some View {
        Section("Agents") {
            ForEach(agents) { agent in
                NavigationLink(value: Route.principal(agent.id)) {
                    HStack {
                        row(agent.name, [agent.clearance, agent.lastSeenAt.map { "seen \(ago($0))" } ?? "never seen"].joined(separator: " · "))
                        if agent.frozen {
                            Spacer()
                            Label("Frozen", systemImage: "snowflake").font(.caption).foregroundStyle(.red)
                        }
                    }
                }
            }
        }
    }

    private func loops(_ loops: Dashboard.Loops) -> some View {
        Section("Open loops (\(loops.matched))") {
            ForEach(loops.items, id: \.self) { loop in
                let text = row(loop.who ?? "Someone", [words(loop.kind), "\(loop.ageDays)d", loop.summary].compactMap { $0 }.joined(separator: " · "))
                if let person = loop.person { NavigationLink(value: Route.person(person)) { text } } else { text }
            }
        }
    }

    private func situation(_ situation: Dashboard.Situation, _ phones: [Dashboard.Phone]) -> some View {
        Section {
            if situation.lines.isEmpty {
                Text("Nothing observed right now").foregroundStyle(.secondary)
            } else {
                ForEach(situation.lines, id: \.self) { Text($0).font(.subheadline) }
            }
            if !phones.isEmpty {
                DisclosureGroup("Phones") {
                    ForEach(phones, id: \.self) { phone in
                        row(phone.name, [phone.person, phone.lastSeenAt.map { "seen \(ago($0))" }].compactMap { $0 }.joined(separator: " · "))
                    }
                }
            }
        } header: {
            Text(["Your situation", situation.dayPart].compactMap { $0 }.joined(separator: " · "))
        }
    }

    private func board(_ posts: [Dashboard.Post]) -> some View {
        Section("Board") {
            ForEach(posts) { post in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Text(post.sender).fontWeight(.semibold)) \(Text("in \(post.thread) · \(ago(post.createdAt))").foregroundStyle(.secondary))").font(.caption)
                    Text(post.body).font(.subheadline).lineLimit(5)
                }
            }
        }
    }

    // MARK: Parts

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
        }
    }

    private func calls(_ count: Int) -> String { "\(count.formatted()) call\(count == 1 ? "" : "s")" }
    private func ago(_ date: Date) -> String { date.formatted(.relative(presentation: .named)) }
    private func words(_ text: String) -> String { text.replacingOccurrences(of: "_", with: " ") }
    private func compact(_ number: Int) -> String { number.formatted(.number.notation(.compactName)) }

    private func load() async {
        do {
            dashboard = try await session.dashboard()
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

enum Money {
    static func text(_ dollars: Double) -> String {
        dollars > 0 && dollars < 0.01 ? "<$0.01" : dollars.formatted(.currency(code: "USD"))
    }
}

/// A few numbers side by side; stacked at the largest text sizes.
struct Stats: View {
    let items: [(label: String, count: Int)]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading) {
                ForEach(items, id: \.label) { Text("\($0.count.formatted()) \($0.label)") }
            }
        } else {
            HStack {
                ForEach(items, id: \.label) { item in
                    VStack(spacing: 2) {
                        Text(item.count.formatted()).font(.title2.weight(.semibold)).monospacedDigit()
                        Text(item.label).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
