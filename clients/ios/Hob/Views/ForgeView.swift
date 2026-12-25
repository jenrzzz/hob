import SwiftUI

/// What the forge has been handed and how each went.
struct ForgeView: View {
    @Environment(Session.self) private var session
    @State private var kind = ""
    @State private var status = ""
    @State private var page: ForgeList?
    @State private var missions: [ForgeMission] = []
    @State private var loadingMore = false
    @State private var loadError: String?

    private struct Filter: Hashable { let kind: String; let status: String }
    private var filter: Filter { Filter(kind: kind, status: status) }

    var body: some View {
        List {
            if let loadError {
                Section {
                    Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Button("Try again") { Task { await load() } }
                }
            }
            if let page {
                Section {
                    Picker("Kind", selection: $kind) {
                        Text("All").tag("")
                        ForEach(page.kinds, id: \.self) { Text(JSONValue.label($0)).tag($0) }
                    }
                    Picker("State", selection: $status) {
                        Text("Any").tag("")
                        ForEach(page.statuses, id: \.self) { Text(Self.state($0)).tag($0) }
                    }
                }
                Section {
                    if missions.isEmpty { Text("No forge missions match").foregroundStyle(.secondary) }
                    ForEach(missions) { mission in
                        NavigationLink(value: Route.forgeMission(mission.id)) { row(mission) }
                    }
                    if page.next != nil, loadError == nil {
                        ProgressView().frame(maxWidth: .infinity)
                            .onAppear { Task { await more() } }
                            .id(missions.count)
                    }
                }
            }
        }
        .overlay { if page == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Forge")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: filter) { await load() }
    }

    static func state(_ status: String) -> String { status == "leased" ? "Working" : JSONValue.label(status) }

    static func color(_ status: String) -> Color {
        switch status {
        case "completed": .green
        case "failed": .red
        case "leased": .blue
        default: .secondary
        }
    }

    private func row(_ mission: ForgeMission) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mission.title).lineLimit(3)
            HStack {
                WardBadge(text: Self.state(mission.status).lowercased(), color: Self.color(mission.status))
                Text([mission.kind, mission.createdAt.formatted(.relative(presentation: .named)), mission.seconds.map { "took \(Took.text(seconds: $0))" },
                      mission.cost.map(Money.text)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func load() async {
        let asked = filter
        do {
            let first = try await session.reading { try await $0.forge(kind: asked.kind, status: asked.status, before: nil) }
            guard !Task.isCancelled, asked == filter else { return }
            page = first
            missions = first.missions
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func more() async {
        guard !loadingMore, let cursor = page?.next else { return }
        loadingMore = true
        defer { loadingMore = false }
        let asked = filter
        do {
            let following = try await session.reading { try await $0.forge(kind: asked.kind, status: asked.status, before: cursor) }
            guard asked == filter, page?.next == cursor else { return }
            page = following
            missions += following.missions
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// One mission: what it was handed, what it reported, and what Claude Code
/// did, session by session.
struct ForgeMissionView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var mission: ForgeMissionDetail?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let mission {
                form(mission)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Mission")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
    }

    private func form(_ mission: ForgeMissionDetail) -> some View {
        Form {
            Section {
                Text(mission.title).font(.headline)
                HStack {
                    WardBadge(text: ForgeView.state(mission.status).lowercased(), color: ForgeView.color(mission.status))
                    if mission.attempts > 1 { Text("attempt \(mission.attempts)").font(.caption).foregroundStyle(.secondary) }
                }
                LabeledContent("Kind", value: mission.kind)
                LabeledContent("Queued", value: mission.createdAt.formatted(date: .abbreviated, time: .shortened))
                if let by = mission.createdBy { LabeledContent("By", value: by) }
                if let seconds = mission.seconds { LabeledContent("Took", value: Took.text(seconds: seconds)) }
                if let cost = mission.cost { LabeledContent("Cost", value: Money.text(cost)) }
                LabeledContent("Realm", value: mission.realm)
            }
            if let error = mission.error {
                Section("Error") { Text(error).font(.system(.footnote, design: .monospaced)).foregroundStyle(.red).textSelection(.enabled) }
            }
            if mission.summary != nil || mission.report != nil || !mission.links.isEmpty {
                Section("Report") {
                    if let summary = mission.summary { Text(summary).textSelection(.enabled) }
                    ForEach(mission.links, id: \.self) { link in Link(link.absoluteString, destination: link) }
                    if let report = mission.report { DisclosureGroup("The whole report") { JSONBlock("Report", report) } }
                }
            }
            Section {
                DisclosureGroup("What it was handed") { JSONBlock("Payload", mission.payload) }
            }
            Section("What Claude Code did") {
                if mission.sessions.isEmpty {
                    Text("Nothing was kept for this mission: it ran before the forge archived its sessions, never reached Claude Code, or its workspace was lost first.")
                        .foregroundStyle(.secondary)
                }
                // The session first, then the subagents it sent out.
                ForEach(mission.sessions.sorted { ($0.id == mission.firstSession ? 0 : 1, $0.side ? 1 : 0) < ($1.id == mission.firstSession ? 0 : 1, $1.side ? 1 : 0) }) { item in
                    NavigationLink(value: Route.forgeSession(mission: mission.id, session: item)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text([item.side ? "subagent" : nil, "\(item.lines.formatted()) lines", ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file),
                                  item.attempt != mission.attempts ? "attempt \(item.attempt)" : nil].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            mission = try await session.reading { [id] in try await $0.forgeMission(id) }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// A Claude Code session as the steps a person follows.
struct ForgeSessionView: View {
    let mission: String
    let item: ForgeSession

    @Environment(Session.self) private var session
    @State private var page: ForgeSteps?
    @State private var steps: [ForgeStep] = []
    @State private var loadingMore = false
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var file: URL?
    @State private var fetching = false

    var body: some View {
        List {
            if let loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Button("Try again") { Task { if page == nil { await load() } else { await more() } } }
            }
            ForEach(steps) { step in
                StepRow(step: step).padding(.leading, step.side ? 16 : 0)
            }
            if let page {
                if page.next != nil, loadError == nil {
                    ProgressView().frame(maxWidth: .infinity)
                        .onAppear { Task { await more() } }
                        .id(steps.count)
                } else if steps.isEmpty {
                    Text("The session file has nothing in it a person would follow.").foregroundStyle(.secondary)
                }
                if page.next == nil, page.skipped > 0 {
                    Text("\(page.skipped.formatted()) lines of bookkeeping are left out here and are in the session file.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .overlay { if page == nil && loadError == nil { ProgressView() } }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Fetched when asked for: a session can be tens of megabytes.
            if let file {
                ShareLink(item: file)
            } else if fetching {
                ProgressView()
            } else {
                Button("Get the session file", systemImage: "arrow.down.doc") { Task { await fetch() } }
            }
        }
        .task { if page == nil { await load() } }
        .refreshable { await load() }
        .failure("Could not get the file", $actionError)
    }

    private func load() async {
        do {
            let first = try await session.reading { try await $0.forgeSteps(mission: mission, session: item.id, from: 0) }
            page = first
            steps = first.steps
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func more() async {
        guard !loadingMore, let from = page?.next else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let following = try await session.reading { try await $0.forgeSteps(mission: mission, session: item.id, from: from) }
            guard page?.next == from else { return }
            page = following
            steps += following.steps
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func fetch() async {
        fetching = true
        defer { fetching = false }
        do {
            let data = try await session.reading { try await $0.forgeSessionFile(mission: mission, session: item.id) }
            let url = FileManager.default.temporaryDirectory.appending(path: "\(mission)-\(item.name.replacingOccurrences(of: " ", with: "-")).jsonl")
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            file = url
        } catch {
            if !Task.isCancelled { actionError = error.localizedDescription }
        }
    }
}

private struct StepRow: View {
    let step: ForgeStep

    private var text: ClippedText { ClippedText(text: step.text ?? "", more: step.more ?? 0) }

    var body: some View {
        switch step.kind {
        case "tool":
            DisclosureGroup {
                JSONBlock("Asked", step.input)
                if let result = step.result {
                    ClippedTextView(ClippedText(text: result.isEmpty ? "(nothing)" : result, more: step.more ?? 0), label: "Came back", code: true, lines: 20)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(step.name ?? "Tool").font(.subheadline.weight(.semibold)).foregroundStyle(step.failed == true ? .red : .primary)
                        if step.failed == true { WardBadge(text: "failed", color: .red) } else if step.result == nil { WardBadge(text: "no result", color: .secondary) }
                    }
                    if let headline = step.headline, !headline.isEmpty {
                        Text(headline).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        case "thinking":
            DisclosureGroup { ClippedTextView(text) } label: {
                Text("Thinking: \(text.text.prefix(120))").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        case "note":
            Text("\(step.name ?? "note"): \(text.text.prefix(1000))").font(.caption).foregroundStyle(.secondary)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(step.kind == "prompt" ? "Told" : "Claude").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ClippedTextView(text, lines: step.kind == "prompt" ? 8 : nil)
            }
        }
    }
}
