import SwiftUI

/// One open loop, to change: its words and kind, when it comes back, how it
/// was settled, or that it never was one (PEOPLE.md, "Loop").
struct LoopView: View {
    let loop: PeopleLoop

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var summary: String
    @State private var kind: String
    @State private var day: Date
    @State private var how = "done"
    @State private var note = ""
    @State private var reason = ""
    @State private var neverAgain = false
    @State private var dismissing = false
    @State private var working = false
    @State private var error: String?

    init(loop: PeopleLoop) {
        self.loop = loop
        _summary = State(initialValue: loop.summary ?? "")
        _kind = State(initialValue: loop.kind)
        _day = State(initialValue: Self.tomorrow)
    }

    private static let kinds = ["owed_reply", "owed_action", "awaiting_them"]
    private static var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date() }
    /// A message is unanswered or it is not: hob won't change that.
    private var unanswered: Bool { loop.kind == "unanswered_inbound" }
    private var words: String { summary.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changed: Bool { words != (loop.summary ?? "") || kind != loop.kind }

    var body: some View {
        Form {
            Section {
                if let person = loop.person {
                    NavigationLink(person.displayName, value: Route.person(person.id))
                } else {
                    Text(loop.who)
                }
                if unanswered {
                    LabeledContent("Kind", value: JSONValue.label(loop.kind))
                } else {
                    Picker("Kind", selection: $kind) {
                        ForEach(Self.kinds, id: \.self) { Text(JSONValue.label($0)).tag($0) }
                    }
                }
                TextField("What is open", text: $summary, axis: .vertical).lineLimit(1...6)
            } footer: {
                Text(["Open \(loop.ageDays) day\(loop.ageDays == 1 ? "" : "s")", loop.whose, loop.realm].compactMap { $0 }.joined(separator: " · ")
                    + (unanswered ? ". A new message from them rewords it." : ""))
            }
            Section {
                if loop.state == "snoozed" {
                    Button("Wake now") { save(until: .now) }
                }
                DatePicker("Until", selection: $day, in: Self.tomorrow..., displayedComponents: .date)
                Button("Snooze") { save(until: .day(day)) }
            } header: {
                Text("Not now")
            } footer: {
                if let until = loop.snoozedUntil, loop.state == "snoozed" {
                    Text("Snoozed until \(until.formatted(date: .abbreviated, time: .omitted)).")
                }
            }
            Section {
                Picker("How", selection: $how) {
                    ForEach(ways, id: \.0) { Text($0.1).tag($0.0) }
                }
                TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                Button("Close loop") {
                    let settling = LoopSettling(how: how, note: note.isEmpty ? nil : note)
                    run { [change, changed] in
                        if changed { try await $0.revise(loop: loop.id, change) }
                        try await $0.settle(loop: loop.id, settling)
                    }
                }
            } header: {
                Text("Settled")
            } footer: {
                if how != "done" { Text("Counts as contact with them, today.") }
            }
            Section {
                Button("Dismiss…", role: .destructive) { dismissing = true }
            } footer: {
                Text("For one that was never a loop, such as a sign-off that needed no answer.")
            }
        }
        .disabled(working)
        .navigationTitle("Open Loop")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if working { ProgressView() } else { Button("Save") { save() }.disabled(!changed) }
            }
        }
        .failure("Not changed", $error)
        .sheet(isPresented: $dismissing) { dismissal }
    }

    private var ways: [(String, String)] {
        loop.kind == "awaiting_them"
            ? [("done", "Done"), ("answered", "They answered"), ("called", "Called them"), ("met", "Saw them")]
            : [("done", "Done"), ("replied", "Replied elsewhere"), ("called", "Called them"), ("met", "Saw them")]
    }

    private var dismissal: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Why", text: $reason, axis: .vertical).lineLimit(2...5)
                } footer: {
                    Text("Kept with the loop, for whoever looks later.")
                }
                if unanswered {
                    Section {
                        Toggle("Never again from this address", isOn: $neverAgain)
                    } footer: {
                        Text("Messages from the number or address this came in on will not open loops any more.")
                    }
                }
            }
            .navigationTitle("Dismiss Loop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismissing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Dismiss") {
                        dismissing = false
                        let why = LoopDismissal(reason: reason, neverAgain: neverAgain)
                        run { try await $0.dismiss(loop: loop.id, why) }
                    }
                    .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// What has been reworded and not saved: it goes with whatever is tapped.
    private var change: LoopChange {
        LoopChange(summary: words != (loop.summary ?? "") ? words : nil, kind: kind != loop.kind ? kind : nil)
    }

    private func save(until: LoopChange.Until? = nil) {
        var change = change
        change.until = until
        run { [change] in try await $0.revise(loop: loop.id, change) }
    }

    /// Do it, then go back to a list that shows it.
    private func run(_ work: @escaping (HobClient) async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do {
                try await session.reading(work)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
