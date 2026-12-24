import SwiftUI

/// A threat the ward is watching, and whatever it proposes, for a person to
/// confirm or decline.
struct WardThreatView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var threat: WardThreat?
    @State private var loadError: String?
    @State private var submitError: String?
    @State private var submitting = false

    var body: some View {
        Group {
            if let threat {
                form(threat)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Threat")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
        .alert("Not decided", isPresented: Binding(get: { submitError != nil }, set: { if !$0 { submitError = nil } })) {
            Button("OK") {}
        } message: {
            Text(submitError ?? "")
        }
    }

    private func form(_ threat: WardThreat) -> some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(threat.title).font(.headline)
                    HStack {
                        if let severity = threat.assessedSeverity { SeverityBadge(severity: severity) }
                        Text(threat.statusText).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(threat.proposals ?? []) { proposal in
                Section(proposal.state == "proposed" ? "The ward proposes" : JSONValue.label(proposal.state)) {
                    Text(proposal.title).font(.headline)
                    if let detail = proposal.detail { Text(detail).textSelection(.enabled) }
                    Field("Affects", proposal.blastRadius)
                    Field("Decided by", proposal.decidedBy)
                    if proposal.state == "proposed" { decision(proposal) }
                }
            }
            Section("Details") {
                Field("CVE", threat.cveIds?.joined(separator: ", "))
                Field("Component", threat.component)
                Field("Confidence", threat.confidence)
                Field("Updated", threat.updatedAt.formatted(date: .abbreviated, time: .shortened))
            }
            if let affected = threat.affected, !affected.isEmpty {
                Section("Matched") {
                    ForEach(Array(affected.enumerated()), id: \.offset) { Text($1.line).font(.subheadline) }
                }
            }
            if let criteria = threat.resolution?["criteria"]?.stringValue {
                Section("Resolved") { Text(criteria) }
            }
        }
    }

    private func decision(_ proposal: WardThreat.Proposal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Ward::Posture, Tier 2: confirming records the decision; a person does the work.
            Text("Confirming records your decision. The ward does not carry it out.")
                .font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button { Task { await decide(proposal, "decline") } } label: { Text("Decline").bold().frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { Task { await decide(proposal, "confirm") } } label: { Text("Confirm").bold().frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .disabled(submitting)
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        do {
            threat = try await session.wardThreat(id)
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func decide(_ proposal: WardThreat.Proposal, _ decision: String) async {
        submitting = true
        defer { submitting = false }
        do {
            threat = try await session.decide(threat: id, proposal: proposal.id, decision)
        } catch {
            submitError = error.localizedDescription
        }
    }
}
