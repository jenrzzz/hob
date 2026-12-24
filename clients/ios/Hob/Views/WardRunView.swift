import SwiftUI

/// Where a ward notification lands: what changed, what the ward makes of it,
/// and the findings to deal with.
struct WardRunView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var run: WardRun?
    @State private var loadError: String?
    @State private var showAcknowledge = false

    var body: some View {
        Group {
            if let run {
                list(run)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Ward")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
    }

    private func list(_ run: WardRun) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(run.triage?.headline ?? run.summary).font(.headline)
                    HStack {
                        if let severity = run.triage?.severity { SeverityBadge(severity: severity) }
                        Text(run.createdAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                    }
                    if let summary = run.triage?.summary { Text(summary).textSelection(.enabled) }
                }
                if !run.complete && !run.sweep {
                    Label("The check did not finish, so more may be wrong than is shown.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(.orange)
                }
            }
            if let steps = run.triage?.nextSteps, !steps.isEmpty {
                Section("Next steps") {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1).").foregroundStyle(.secondary).monospacedDigit()
                            Text(step).textSelection(.enabled)
                        }
                    }
                }
            }
            section("New", run.changes.new)
            section("Back again", run.changes.reopened)
            section("Acknowledgement expired", run.changes.expiredAcks)
            section("Resolved", run.changes.resolved)
            Section {
                NavigationLink("All Findings", value: Route.ward)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !run.open.isEmpty {
                Button { showAcknowledge = true } label: {
                    Text(run.open.count == 1 ? "Acknowledge" : "Acknowledge All \(run.open.count)").bold().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
                .background(.bar)
                .accessibilityIdentifier("acknowledge")
            }
        }
        .sheet(isPresented: $showAcknowledge) {
            AcknowledgeSheet(findings: run.open) { Task { await load() } }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ findings: [WardFinding]) -> some View {
        if !findings.isEmpty {
            Section("\(title) (\(findings.count))") {
                ForEach(findings) { finding in
                    NavigationLink(value: Route.wardFinding(finding.id)) { FindingRow(finding: finding) }
                }
            }
        }
    }

    private func load() async {
        do {
            run = try await session.wardRun(id)
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}
