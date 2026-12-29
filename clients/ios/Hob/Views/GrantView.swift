import SwiftUI

/// One rule: its effect, the arguments it admits, the reviewer's guidance,
/// and whether it may send things down a realm, all editable, and every
/// change made to them.
struct GrantView: View {
    let id: Int

    @Environment(Session.self) private var session
    @State private var grant: Grant?
    @State private var effect = ""
    @State private var guidance = ""
    @State private var constraints = ""
    @State private var rationale = ""
    @State private var releaseDownTo = ""
    @State private var releaseDefault = ""
    @State private var releaseEffect = "review"
    @State private var releaseGuidance = ""
    @State private var saving = false
    @State private var loadError: String?
    @State private var saveError: String?

    var body: some View {
        Group {
            if let grant {
                form(grant)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Grant")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { if grant == nil { await load() } }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }.disabled(!edited)
                }
            }
        }
        .alert("Not saved", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK") {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private func form(_ grant: Grant) -> some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(grant.agent ?? "Every agent").font(.headline)
                    Text(grant.capability).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    Text("Held since \(grant.createdAt.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Effect", selection: $effect) {
                    ForEach(Grant.effects, id: \.self) { Text($0).tag($0) }
                }
            } footer: {
                Text(Self.meaning(effect))
            }
            Section {
                TextField("None", text: $constraints, axis: .vertical)
                    .jsonEntry()
                    .accessibilityLabel("Constraints")
            } header: {
                Text("Constraints")
            } footer: {
                Text("Which arguments it may send, as JSON: in, max or pattern for each. Empty means any.")
            }
            Section {
                TextField("None", text: $guidance, axis: .vertical)
                    .lineLimit(2...10)
                    .accessibilityLabel("Guidance")
            } header: {
                Text("Guidance")
            } footer: {
                Text("What the reviewer is told when judging this agent's asks.")
            }
            if !(grant.lands ?? []).isEmpty || !(grant.release?.isNone ?? true) { releaseSection(grant) }
            if edited {
                Section("Why") { CommentField(text: $rationale) }
            }
            if let limits = grant.limits, !limits.isEmpty {
                Section("Limits") { JSONBlock("Set with the grant", limits) }
            }
            Section("History") {
                if let history = grant.history, !history.isEmpty {
                    ForEach(history) { change($0) }
                } else {
                    Text("No changes recorded.").foregroundStyle(.secondary)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { if !edited { await load() } }
    }

    /// Whether it may send things down a realm, how far, and who reads them.
    private func releaseSection(_ grant: Grant) -> some View {
        let realms = grant.realms ?? []
        return Section {
            Picker("Send down to", selection: $releaseDownTo) {
                Text("Not at all").tag("")
                ForEach(realms, id: \.self) { Text($0).tag($0) }
            }
            .accessibilityIdentifier("release-down-to")
            if !releaseDownTo.isEmpty {
                Picker("Boards land at", selection: $releaseDefault) {
                    Text("Where it asks from").tag("")
                    ForEach(realms, id: \.self) { Text($0).tag($0) }
                }
                Picker("Read by", selection: $releaseEffect) {
                    Text("The reviewer").tag("review")
                    Text("A person").tag("confirm")
                }
                TextField("What it may send down", text: $releaseGuidance, axis: .vertical)
                    .lineLimit(2...10)
                    .accessibilityLabel("Release guidance")
            }
        } header: {
            Text("Release")
        } footer: {
            Text(releaseFooter(grant))
        }
    }

    private func releaseFooter(_ grant: Grant) -> String {
        let lands = grant.lands ?? []
        let applies = lands.isEmpty ? "Nothing this rule covers lands anywhere, so this does nothing." : "Applies to \(lands.joined(separator: ", "))."
        guard !releaseDownTo.isEmpty else {
            return "Lets \(grant.agent ?? "it") put something where a realm below the one it asks from will see it, once all of it has been read. \(applies)"
        }
        let reader = releaseEffect == "confirm" ? "You read every one." : "The release reviewer reads each, and asks you when unsure."
        return "\(applies) \(reader) What it may send is an allowlist: anything it does not cover is refused."
    }

    private var release: GrantRelease {
        guard !releaseDownTo.isEmpty else { return GrantRelease() }
        let words = releaseGuidance.trimmingCharacters(in: .whitespacesAndNewlines)
        return GrantRelease(downTo: releaseDownTo, default: releaseDefault.isEmpty ? nil : releaseDefault, effect: releaseEffect,
                            guidance: words.isEmpty ? nil : words)
    }

    private func change(_ change: Grant.Change) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Text(change.by).fontWeight(.semibold)) \(Text(change.createdAt, format: .relative(presentation: .named)).foregroundStyle(.secondary))")
                .font(.subheadline)
            if let move = change.effect { moved("Effect", move.old, move.new) }
            if let move = change.constraints { moved("Constraints", move.old?.compact, move.new?.compact) }
            if let move = change.guidance { moved("Guidance", move.old, move.new) }
            if let move = change.release { moved("Release", move.old?.summary, move.new?.summary) }
            Field("Why", change.rationale)
            if let petition = change.petition {
                NavigationLink(value: Route.petition(petition)) { Text("From a petition").font(.footnote) }
            }
        }
        .padding(.vertical, 2)
    }

    private func moved(_ label: String, _ old: String?, _ new: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(old.flatMap { $0.isEmpty ? nil : $0 } ?? "none").strikethrough().foregroundStyle(.secondary)
            Text(new.flatMap { $0.isEmpty ? nil : $0 } ?? "none")
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    private static func meaning(_ effect: String) -> String {
        switch effect {
        case "allow": return "Runs without asking. A capability only a person may approve still comes to you."
        case "review": return "The reviewer judges each ask, by the guidance below."
        case "confirm": return "Each ask waits for a person."
        case "deny": return "Every ask is refused."
        default: return ""
        }
    }

    // What the fields held when loaded, to tell an edit from what was there.
    private func text(_ value: JSONValue?) -> String { value.flatMap { $0.isEmpty ? nil : $0.pretty } ?? "" }

    private var edited: Bool {
        guard let grant else { return false }
        return effect != grant.effect || guidance != (grant.guidance ?? "") || constraints != text(grant.constraints) || releaseEdited
    }

    private var releaseEdited: Bool {
        guard let grant else { return false }
        return release != (grant.release.flatMap { $0.isNone ? nil : $0 } ?? GrantRelease())
    }

    private func show(_ row: Grant) {
        grant = row
        effect = row.effect
        guidance = row.guidance ?? ""
        constraints = text(row.constraints)
        rationale = ""
        releaseDownTo = row.release?.downTo ?? ""
        releaseDefault = row.release?.default ?? ""
        releaseEffect = row.release?.effect ?? "review"
        releaseGuidance = row.release?.guidance ?? ""
    }

    private func load() async {
        do {
            show(try await session.grant(id))
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func save() async {
        guard let grant else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        saving = true
        defer { saving = false }
        do {
            var change = GrantChange()
            if effect != grant.effect { change.effect = effect }
            if guidance != (grant.guidance ?? "") { change.guidance = guidance }
            if constraints != text(grant.constraints) { change.constraints = try JSONValue.object(from: constraints) }
            if releaseEdited { change.release = release }
            let why = rationale.trimmingCharacters(in: .whitespacesAndNewlines)
            change.rationale = why.isEmpty ? nil : why
            show(try await session.update(grant: id, change))
        } catch {
            saveError = error.localizedDescription
        }
    }
}

extension JSONValue {
    /// On one line, for before and after.
    var compact: String {
        guard let data = try? JSONEncoder().encode(self), let text = String(data: data, encoding: .utf8) else { return pretty }
        return isEmpty ? "" : text
    }
}

extension View {
    /// A field for typing JSON: no capitals, corrections, or curly quotes.
    func jsonEntry() -> some View {
        self.font(.system(.footnote, design: .monospaced))
            .lineLimit(2...12)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
    }
}
