import SwiftUI

/// One finding: what the check says, how long it has said so, what the
/// household has written about it, and acknowledging it or taking that back.
struct WardFindingView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var finding: WardFinding?
    @State private var loadError: String?
    @State private var submitError: String?
    @State private var submitting = false
    @State private var showAcknowledge = false

    var body: some View {
        Group {
            if let finding {
                form(finding)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Finding")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
        .alert("Not changed", isPresented: Binding(get: { submitError != nil }, set: { if !$0 { submitError = nil } })) {
            Button("OK") {}
        } message: {
            Text(submitError ?? "")
        }
    }

    private func form(_ finding: WardFinding) -> some View {
        Form {
            Section {
                HStack {
                    Text(finding.subject).font(.headline).textSelection(.enabled)
                    Spacer()
                    LevelBadge(finding: finding)
                }
                Text(finding.detail).textSelection(.enabled)
            }
            Section("Seen") {
                Field("First", finding.firstSeenAt.formatted(date: .abbreviated, time: .shortened))
                Field("Last", finding.lastSeenAt.formatted(date: .abbreviated, time: .shortened))
                Field("Resolved", finding.resolvedAt?.formatted(date: .abbreviated, time: .shortened))
                Field("Check", finding.check)
            }
            if finding.state == "acknowledged" {
                Section("Acknowledged") {
                    Field("By", finding.acknowledgedBy)
                    Field("Note", finding.ackNote)
                    Field("Until", finding.ackUntil?.formatted(date: .abbreviated, time: .omitted) ?? "It resolves")
                }
            }
            if let notes = finding.notes, !notes.isEmpty {
                Section("Notes on \(finding.subject)") {
                    ForEach(notes) { note in
                        Field([note.author ?? "ward", note.createdAt.formatted(date: .abbreviated, time: .omitted)].joined(separator: " · "), note.body)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if finding.state != "resolved" { bar(finding) }
        }
        .sheet(isPresented: $showAcknowledge) {
            AcknowledgeSheet(findings: [finding]) { Task { await load() } }
        }
    }

    private func bar(_ finding: WardFinding) -> some View {
        Group {
            if finding.isOpen {
                Button { showAcknowledge = true } label: { Text("Acknowledge").bold().frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("acknowledge")
            } else {
                Button { Task { await reopen() } } label: { Text("Put Back on the Open List").bold().frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("unacknowledge")
            }
        }
        .controlSize(.large)
        .disabled(submitting)
        .padding()
        .background(.bar)
    }

    private func load() async {
        do {
            finding = try await session.wardFinding(id)
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func reopen() async {
        submitting = true
        defer { submitting = false }
        do {
            try await session.unacknowledge(id)
            await load()
        } catch {
            submitError = error.localizedDescription
        }
    }
}
