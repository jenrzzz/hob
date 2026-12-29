import SwiftUI

/// One request at the sentinel that policy, or the reviewer, left for a
/// person: allow it (hob runs it as the agent) or deny it.
struct RequestView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var request: SentinelRequest?
    @State private var loadError: String?
    @State private var comment = ""
    @State private var submitting = false
    @State private var submitError: String?
    @State private var confirmingFabricated = false
    @State private var confirmingRecall = false
    @State private var recallReason = ""

    var body: some View {
        Group {
            if let request {
                form(request)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Request")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
        .alert("Not decided", isPresented: Binding(get: { submitError != nil }, set: { if !$0 { submitError = nil } })) {
            Button("OK") {}
        } message: {
            Text(submitError ?? "")
        }
    }

    private func form(_ request: SentinelRequest) -> some View {
        Form {
            Section("Asks for") {
                HStack {
                    Text(request.agent).font(.headline)
                    Spacer()
                    StatusBadge(status: request.status)
                }
                Text(request.capability).font(.system(.body, design: .monospaced))
                Field("Reason", request.reason)
                Field("Asked", request.createdAt.formatted(date: .abbreviated, time: .shortened) + " · realm " + request.realm)
                Field("On mission", request.onMission)
            }

            if let claim = request.claim { claimSection(claim, request) }
            if let release = request.release { releaseSection(release, request) }

            if let context = request.context {
                DecisionContextSections(requestID: request.id, context: context)
                Section {
                    DisclosureGroup("As sent") { JSONBlock("Arguments", request.arguments?.withoutFiles) }
                }
            } else {
                ArgumentsSection(value: request.arguments)
            }

            Section(request.decidedBy == "human" ? "Decision" : "Verdict so far") {
                Field("Decision", request.decision)
                Field("Rationale", request.rationale)
                Field("Decided by", [request.decidedBy, request.decider].compactMap { $0 }.joined(separator: " · "))
                DecidingCostRow(usage: request.usage)
                if let review = request.review, !review.isEmpty {
                    DisclosureGroup("Reviewer's notes") { JSONBlock("Review", review) }
                }
            }

            if request.result != nil || request.error != nil || request.mission != nil {
                Section("Outcome") {
                    JSONBlock("Result", request.result)
                    Field("Mission", request.mission)
                    if let error = request.error {
                        Field("Error", error).foregroundStyle(.red)
                    }
                }
            }

            Section("The grant it asks under") {
                if let grant = request.grant {
                    NavigationLink(value: Route.grant(grant.id)) { HeldGrantRow(grant: grant) }
                } else {
                    Text("None of its own; the capability's default applies.").foregroundStyle(.secondary)
                }
            }

            if let related = request.related, !related.isEmpty {
                Section("Its other asks for this") {
                    ForEach(related) { other in
                        NavigationLink(value: Route.request(other.id)) { relatedRow(other) }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if request.needsPerson { decisionBar }
        }
    }

    /// The agent says a person already agreed. A spot-checked one waits for
    /// that person to say whether they did.
    private func claimSection(_ claim: AuthorizationClaim, _ request: SentinelRequest) -> some View {
        Section {
            Field("It says you said", claim.quote.map { "“\($0)”" })
            if claim.spotChecked && request.needsPerson {
                Button("I never said that", role: .destructive) { confirmingFabricated = true }
                    .disabled(submitting)
                    .confirmationDialog("Deny, and freeze \(request.agent)?", isPresented: $confirmingFabricated, titleVisibility: .visible) {
                        Button("Deny and freeze", role: .destructive) { Task { await submit("deny", fabricated: true) } }
                    } message: {
                        Text("Says \(request.agent) made up the quote. Its capabilities stop until a person unfreezes it.")
                    }
            } else {
                Field("Claim", JSONValue.label(claim.status))
            }
        } header: {
            Text("Claimed authority")
        }
    }

    /// It was asked from a higher realm than where it lands. Held, allowing
    /// it is what lets it down; done, it can be taken back.
    private func releaseSection(_ release: RequestRelease, _ request: SentinelRequest) -> some View {
        Section {
            Field("Goes down", release.crossing)
            Field("To", release.sink)
            Field("Read by", release.readBy)
            Field("It said", release.rationale)
            if release.recalled {
                Field("Recalled", [release.recalledBy.map { "by \($0)" }, release.recalledBecause].compactMap { $0 }.joined(separator: ": "))
                Field("Taken down", release.takenDown)
            } else if request.canRecall == true {
                Button("Recall", role: .destructive) { confirmingRecall = true }
                    .disabled(submitting)
                    .accessibilityIdentifier("recall")
                    .alert("Take it back?", isPresented: $confirmingRecall) {
                        TextField("Why (optional)", text: $recallReason)
                        Button("Recall", role: .destructive) { Task { await recall() } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("What this put up comes down, and \(request.agent)'s releases with \(request.capability) wait for a person from now on.")
                    }
            }
        } header: {
            Text("Release")
        } footer: {
            if request.needsPerson {
                Text("Allowed, everything it carries is seen at \(release.to). Read it all first.")
            } else if request.canRecall == true {
                Text("If this should not have gone out, recall it.")
            }
        }
    }

    private func relatedRow(_ other: RelatedRequest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(other.reason ?? "No reason given").lineLimit(2)
                Spacer()
                StatusBadge(status: other.status)
            }
            Text([other.createdAt.formatted(.relative(presentation: .named)), other.decidedBy.map { "by \($0)" }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var decisionBar: some View {
        DecisionBar(comment: $comment, submitting: submitting) {
            Button(role: .destructive) { Task { await submit("deny") } } label: {
                Text("Deny").bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .accessibilityIdentifier("deny")
            Button { Task { await submit("allow") } } label: {
                Text("Allow").bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("allow")
        }
    }

    private func load() async {
        do {
            request = try await session.request(id)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func recall() async {
        submitting = true
        defer { submitting = false }
        do {
            let trimmed = recallReason.trimmingCharacters(in: .whitespacesAndNewlines)
            request = try await session.recall(request: id, rationale: trimmed.isEmpty ? nil : trimmed)
            recallReason = ""
        } catch {
            submitError = error.localizedDescription
        }
    }

    private func submit(_ decision: String, fabricated: Bool? = nil) async {
        submitting = true
        defer { submitting = false }
        do {
            let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
            request = try await session.decide(request: id, RequestDecision(decision: decision, rationale: trimmed.isEmpty ? nil : trimmed, fabricated: fabricated))
            comment = ""
        } catch {
            submitError = error.localizedDescription
        }
    }
}
