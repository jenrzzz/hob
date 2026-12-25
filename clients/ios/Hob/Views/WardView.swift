import SwiftUI

/// How the house stands: the checks, open threats, and every finding, to
/// open one at a time or acknowledge several at once.
struct WardView: View {
    @Environment(Session.self) private var session
    @State private var findings: [WardFinding]?
    @State private var state = "open"
    @State private var search = ""
    @State private var selection = Set<String>()
    @State private var editMode = EditMode.inactive
    @State private var acknowledging: Batch?
    @State private var loadError: String?
    @State private var message: String?

    var body: some View {
        List(selection: $selection) {
            if let loadError {
                Section { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
            if !editMode.isEditing && search.isEmpty { overview }
            Section {
                Picker("Findings", selection: $state) {
                    Text("Open").tag("open")
                    Text("Acknowledged").tag("acknowledged")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .selectionDisabled()
            }
            if findings == nil && loadError == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if shown.isEmpty && loadError == nil {
                ContentUnavailableView(search.isEmpty ? "Nothing \(state)" : "No matches", systemImage: "checkmark.shield")
            }
            ForEach(Self.levels, id: \.level) { level, title in
                let rows = shown.filter { $0.level == level }
                if !rows.isEmpty {
                    Section("\(title) (\(rows.count))") {
                        ForEach(rows) { finding in
                            NavigationLink(value: Route.wardFinding(finding.id)) { FindingRow(finding: finding) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Ward")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Host, app or problem")
        .environment(\.editMode, $editMode)
        // Its own bar takes the tabs' place while several are picked.
        .toolbar(editMode.isEditing ? .hidden : .automatic, for: .tabBar)
        .toolbar {
            if state == "open" && !shown.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editMode.isEditing ? "Done" : "Select") { setEditing(!editMode.isEditing) }
                }
            }
            if editMode.isEditing {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(allSelected ? "Select None" : "Select All") {
                        selection = allSelected ? [] : Set(shown.map(\.id))
                    }
                    Spacer()
                    Button("Acknowledge (\(picked.count))") {
                        acknowledging = Batch(findings: picked)
                    }
                    .disabled(picked.isEmpty)
                }
            }
        }
        .sheet(item: $acknowledging) { batch in
            AcknowledgeSheet(findings: batch.findings) {
                setEditing(false)
                Task { await load() }
            }
        }
        .alert("Ward", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
        .refreshable { await load() }
        .task(id: state) { await load() }
        .onChange(of: state) {
            findings = nil
            setEditing(false)
        }
    }

    /// The findings picked when the sheet opened. The sheet's item, not state
    /// beside a flag, which the sheet can read before it is set.
    private struct Batch: Identifiable {
        let id = UUID()
        let findings: [WardFinding]
    }

    private static let levels = [(level: "fail", title: "Failing"), (level: "error", title: "Errors"), (level: "warn", title: "Warnings")]

    @ViewBuilder
    private var overview: some View {
        if let triage = session.ward?.triage, let run = triage.run {
            Section("Last change") {
                NavigationLink(value: Route.wardRun(run)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(triage.headline ?? "Ward run")
                        if let at = triage.at {
                            Text(at, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if let threats = session.ward?.threats, !threats.isEmpty {
            Section("Threats") {
                ForEach(threats) { threat in
                    NavigationLink(value: Route.wardThreat(threat.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(threat.title)
                            Text([threat.statusText, threat.assessedSeverity].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if let checks = session.ward?.checks {
            Section("Checks") {
                ForEach(checks) { check in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(JSONValue.label(check.slug))
                            Text(lastRun(check)).font(.caption).foregroundStyle(check.stale ? .red : .secondary)
                        }
                        Spacer()
                        if check.onDemand == true {
                            Button("Check Now") { Task { await run(check) } }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    private var shown: [WardFinding] {
        guard !search.isEmpty else { return findings ?? [] }
        return (findings ?? []).filter { $0.message.localizedCaseInsensitiveContains(search) }
    }

    /// Only what is on screen: a selection hidden by a search is not acted on.
    private var picked: [WardFinding] { shown.filter { selection.contains($0.id) } }
    private var allSelected: Bool { !shown.isEmpty && picked.count == shown.count }

    private func lastRun(_ check: WardCheck) -> String {
        guard let at = check.lastCompletedAt else { return "Never completed" }
        return (check.stale ? "Overdue; last ran " : "Ran ") + at.formatted(.relative(presentation: .named))
    }

    private func setEditing(_ on: Bool) {
        withAnimation { editMode = on ? .active : .inactive }
        selection = []
    }

    private func load() async {
        let wanted = state
        do {
            async let status: Void = session.refreshWard()
            let rows = try await session.wardFindings(state: wanted)
            await status
            guard wanted == state else { return }
            findings = rows
            loadError = nil
        } catch {
            if Task.isCancelled { return }
            loadError = error.localizedDescription
        }
    }

    private func run(_ check: WardCheck) async {
        do {
            let queued = try await session.runWardCheck(check.slug)
            message = queued.queuedBefore
                ? "A check is already queued or running."
                : "Queued. A full scan takes about fifteen minutes; you get a notification if anything changed."
        } catch {
            message = error.localizedDescription
        }
    }
}
