import SwiftUI

/// One petition: what the agent wants, what the steward thought, and the
/// person's decision — grant an existing capability at an effect, build a
/// new one through the forge, or deny.
struct PetitionView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var petition: Petition?
    @State private var loadError: String?
    @State private var decision = "grant"
    @State private var capability = ""
    @State private var effect = "review"
    @State private var guidance = ""
    @State private var constraints = ""
    @State private var unbounded = false
    @State private var started = false
    @State private var comment = ""
    @State private var submitting = false
    @State private var submitError: String?

    var body: some View {
        Group {
            if let petition {
                form(petition)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Petition")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
        .alert("Not decided", isPresented: Binding(get: { submitError != nil }, set: { if !$0 { submitError = nil } })) {
            Button("OK") {}
        } message: {
            Text(submitError ?? "")
        }
    }

    private func form(_ petition: Petition) -> some View {
        Form {
            Section {
                HStack {
                    Text(petition.agent).font(.headline)
                    Spacer()
                    StatusBadge(status: petition.status)
                }
                Text(petition.want)
                Field("Reason", petition.reason)
                Field("Asked", petition.createdAt.formatted(date: .abbreviated, time: .shortened) + " · realm " + petition.realm)
                Field("On mission", petition.onMission)
            } header: {
                Text("Wants")
            }

            if petition.needsPerson { choice(petition) }

            Section(petition.decidedBy == "human" ? "Decision" : "Steward") {
                Field("Action", [petition.action, petition.recommendation.map { "(recommended \($0))" }].compactMap { $0 }.joined(separator: " "))
                Field("Rationale", petition.rationale)
                Field("Decided by", [petition.decidedBy, petition.decider].compactMap { $0 }.joined(separator: " · "))
                Field("Cost of deciding", petition.usage?.text)
                if let review = petition.review, !review.isEmpty {
                    DisclosureGroup("Steward's notes") { JSONBlock("Review", review) }
                }
            }

            if let held = petition.held {
                Section("Already held") {
                    NavigationLink(value: Route.grant(held.id)) { HeldGrantRow(grant: held) }
                }
            }

            if petition.capability != nil || petition.effect != nil {
                Section("Capability") {
                    Field("Name", petition.capability)
                    Field("Effect", petition.effect)
                }
            }

            ArgumentsSection(title: "Example arguments", value: petition.arguments)

            if let spec = petition.spec, !spec.isEmpty {
                Section(spec["description"] == nil ? "Proposed bounds" : "Spec") {
                    Field("Description", spec["description"]?.stringValue)
                    Field("Kind · realm", [spec["kind"]?.stringValue, spec["realm"]?.stringValue].compactMap { $0 }.joined(separator: " · "))
                    Field("Behaviour", spec["behaviour"]?.stringValue)
                    Field("Acceptance", spec["acceptance"]?.lines)
                    Field("Notes", spec["notes"]?.stringValue)
                    JSONBlock("Constraints", spec["constraints"])
                    JSONBlock("Limits", spec["limits"])
                    Field("Guidance", spec["guidance"]?.stringValue)
                    JSONBlock("Input schema", spec["input_schema"] ?? spec["input_schema_json"])
                }
            }

            if petition.mission != nil || petition.pullRequest != nil || petition.error != nil || petition.policy != nil {
                Section("Outcome") {
                    Field("Build mission", petition.mission)
                    if let pr = petition.pullRequest, let url = URL(string: pr) {
                        Link(destination: url) { Label(pr, systemImage: "arrow.up.right.square") }
                    }
                    if let policy = petition.policy {
                        NavigationLink(value: Route.grant(policy)) { Text("The grant") }
                    }
                    if let error = petition.error {
                        Field("Error", error).foregroundStyle(.red)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if petition.needsPerson { decisionBar }
        }
    }

    /// The choice, near the top: the bar's one button does whatever is chosen here.
    private func choice(_ petition: Petition) -> some View {
        Section("Your decision") {
            Picker("Decision", selection: $decision) {
                Text("Grant").tag("grant")
                Text("Build").tag("build")
                Text("Deny").tag("deny")
            }
            .pickerStyle(.segmented)
            if decision == "grant" {
                TextField("Capability", text: $capability)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Picker("Effect", selection: $effect) {
                    Text("allow").tag("allow")
                    Text("review").tag("review")
                    Text("confirm").tag("confirm")
                }
                // hob fills in what this app leaves out (Steward#inherit_bounds), for the capability they were proposed for.
                if forProposed(petition), petition.held == nil, petition.proposesBounds {
                    Toggle("Grant without the proposed bounds", isOn: $unbounded)
                } else if !forProposed(petition), petition.proposesBounds || petition.held != nil {
                    Label("The bounds here are for another capability and will not apply. Edit them to set your own.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                }
                if !unbounded {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Guidance for the reviewer").font(.caption).foregroundStyle(.secondary)
                        TextField("None", text: $guidance, axis: .vertical).lineLimit(1...8).accessibilityLabel("Guidance")
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Constraints, as JSON").font(.caption).foregroundStyle(.secondary)
                        TextField("None", text: $constraints, axis: .vertical).jsonEntry().accessibilityLabel("Constraints")
                    }
                    if petition.held != nil, forProposed(petition), petition.proposesBounds {
                        Button("Use what the steward proposed") {
                            if let proposed = petition.spec?["guidance"]?.stringValue, !proposed.isEmpty { guidance = proposed }
                            if let proposed = petition.spec?["constraints"], !proposed.isEmpty { constraints = proposed.pretty }
                        }
                    }
                    if clearedBounds(petition) {
                        Label(petition.held == nil ? "Left blank, the proposed ones still apply." : "Left blank, the grant keeps what it has.", systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if decision == "build" {
                Text(petition.spec?["description"] != nil ? "The forge builds the steward's spec below and opens a pull request." : "There is no spec to build from; the steward drafts one when it recommends a build.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// Whether the capability typed is the one the steward's bounds are for.
    private func forProposed(_ petition: Petition) -> Bool {
        capability.trimmingCharacters(in: .whitespaces) == (petition.capability ?? petition.spec?["name"]?.stringValue)
    }

    /// The bounds the form starts with: what the agent holds, or what the steward proposed.
    private func startingGuidance(_ petition: Petition) -> String {
        petition.held?.guidance ?? petition.spec?["guidance"]?.stringValue ?? ""
    }

    private func startingConstraints(_ petition: Petition) -> String {
        let held = petition.held?.constraints.flatMap { $0.isEmpty ? nil : $0 }
        return (held ?? petition.spec?["constraints"]).flatMap { $0.isEmpty ? nil : $0.pretty } ?? ""
    }

    private func clearedBounds(_ petition: Petition) -> Bool {
        forProposed(petition) && ((guidance.isEmpty && !startingGuidance(petition).isEmpty) || (constraints.isEmpty && !startingConstraints(petition).isEmpty))
    }

    private var decisionBar: some View {
        DecisionBar(comment: $comment, submitting: submitting) {
            Button(role: decision == "deny" ? .destructive : nil) { Task { await submit() } } label: {
                Group {
                    if submitting { ProgressView() } else { Text(buttonTitle).bold() }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(decision == "deny" ? .red : .accentColor)
            .disabled(decision == "grant" && capability.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("decide")
        }
    }

    private var buttonTitle: String {
        switch decision {
        case "grant": return "Grant \(capability) at \(effect)"
        case "build": return "Build it"
        default: return "Deny"
        }
    }

    private func load() async {
        do {
            let row = try await session.petition(id)
            petition = row
            loadError = nil
            // A refresh keeps what the person has typed.
            guard !started else { return }
            started = true
            capability = row.capability ?? row.spec?["name"]?.stringValue ?? ""
            guidance = startingGuidance(row)
            constraints = startingConstraints(row)
            if let recommended = row.effect { effect = recommended }
            if row.recommendation == "build" || (row.action == "build" && row.status == "failed") { decision = "build" }
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// The bounds as shown. For another capability they only go once edited:
    /// what the form started with was not meant for it.
    private func bound(_ body: inout PetitionDecision, _ petition: Petition) throws {
        let meant = forProposed(petition)
        if !guidance.isEmpty, meant || guidance != startingGuidance(petition) { body.guidance = guidance }
        if !constraints.isEmpty, meant || constraints != startingConstraints(petition) { body.constraints = try JSONValue.object(from: constraints) }
    }

    private func submit() async {
        submitting = true
        defer { submitting = false }
        do {
            let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
            var body = PetitionDecision(decision: decision, rationale: trimmed.isEmpty ? nil : trimmed)
            if decision == "grant", let petition {
                body.capability = capability.trimmingCharacters(in: .whitespaces)
                body.effect = effect
                if unbounded && forProposed(petition) && petition.held == nil && petition.proposesBounds {
                    body.unbounded = true
                } else {
                    try bound(&body, petition)
                }
            }
            petition = try await session.decide(petition: id, body)
            comment = ""
        } catch {
            submitError = error.localizedDescription
        }
    }
}
