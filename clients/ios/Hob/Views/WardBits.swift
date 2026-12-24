import SwiftUI

/// A finding in a list: what it is about, what is wrong, how bad.
struct FindingRow: View {
    let finding: WardFinding

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(finding.subject).font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer()
                LevelBadge(finding: finding)
            }
            Text(finding.detail).font(.body).lineLimit(3)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var caption: String {
        switch finding.state {
        case "acknowledged":
            return ["Acknowledged", finding.ackUntil.map { "until " + $0.formatted(date: .abbreviated, time: .omitted) }, finding.ackNote]
                .compactMap { $0 }.joined(separator: " · ")
        case "resolved": return "First seen " + finding.firstSeenAt.formatted(date: .abbreviated, time: .omitted)
        default: return "Since " + finding.firstSeenAt.formatted(date: .abbreviated, time: .omitted)
        }
    }
}

struct LevelBadge: View {
    let finding: WardFinding

    var body: some View {
        if finding.state == "resolved" {
            WardBadge(text: "resolved", color: .green)
        } else {
            WardBadge(text: finding.level, color: finding.level == "warn" ? .orange : .red)
        }
    }
}

struct SeverityBadge: View {
    let severity: String

    var body: some View {
        WardBadge(text: severity, color: color)
    }

    private var color: Color {
        switch severity {
        case "urgent", "critical", "high": return .red
        case "attention", "medium": return .orange
        default: return .secondary
        }
    }
}

private struct WardBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

/// "I know about this": a note, and when to be asked again.
struct AcknowledgeSheet: View {
    let findings: [WardFinding]
    var done: () -> Void

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var term = Term.quarter
    @State private var submitting = false
    @State private var error: String?

    enum Term: String, CaseIterable, Identifiable {
        case month = "30 days"
        case quarter = "90 days"
        case year = "A year"
        case resolved = "Until it resolves"

        var id: Self { self }
        var until: Date? {
            switch self {
            case .month: return Calendar.current.date(byAdding: .day, value: 30, to: .now)
            case .quarter: return Calendar.current.date(byAdding: .day, value: 90, to: .now)
            case .year: return Calendar.current.date(byAdding: .year, value: 1, to: .now)
            case .resolved: return nil
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Why this is fine for now", text: $note, axis: .vertical)
                        .lineLimit(2...6)
                    Picker("For", selection: $term) {
                        ForEach(Term.allCases) { Text($0.rawValue).tag($0) }
                    }
                } footer: {
                    Text(term == .resolved
                        ? "Leaves the open list for good, unless it resolves and comes back. Nothing on the server changes."
                        : "Leaves the open list until then, when the ward asks again. Nothing on the server changes.")
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
                Section(findings.count == 1 ? "Finding" : "\(findings.count) findings") {
                    ForEach(findings) { FindingRow(finding: $0) }
                }
            }
            .navigationTitle("Acknowledge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await submit() } }
                        .disabled(submitting)
                        .accessibilityIdentifier("save-acknowledgement")
                }
            }
        }
        .interactiveDismissDisabled(submitting)
    }

    private func submit() async {
        submitting = true
        defer { submitting = false }
        do {
            try await session.acknowledge(findings, note: note, until: term.until)
            done()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
