import SwiftUI

/// One model call: how it went, what it cost, what came back, what the model
/// saw, and the calls around it.
struct UsageCallView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var call: UsageCallDetail?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let call {
                form(call)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(call?.operation ?? "Call")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
    }

    private func form(_ call: UsageCallDetail) -> some View {
        Form {
            if call.status != "success" { outcome(call) }
            facts(call)
            response(call)
            prompt(call)
            others("Attempts at this prompt", call.attempts)
            others("Other calls for this", call.related)
        }
    }

    private func outcome(_ call: UsageCallDetail) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(call)).font(.headline)
                if let error = call.error { Text(error).textSelection(.enabled) }
                if call.status == "empty" {
                    Text("It stopped normally with no text and no tool call. That is not a refusal.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func headline(_ call: UsageCallDetail) -> String {
        switch call.status {
        case "refused": "The model refused"
        case "empty": "The model said nothing"
        case "rate_limited": "Rate limited by \(call.provider ?? "the provider")"
        default: "The call failed"
        }
    }

    private func facts(_ call: UsageCallDetail) -> some View {
        Section {
            LabeledContent("When", value: call.at.formatted(date: .abbreviated, time: .standard))
            LabeledContent("Who", value: [call.who, call.surface.map { "via \($0)" }].compactMap { $0 }.joined(separator: " "))
            Field("Model", [call.model, call.provider.map { "on \($0)" }].compactMap { $0 }.joined(separator: " "))
            Field("Role", call.role)
            LabeledContent("Cost", value: call.cost.map { $0.formatted(.currency(code: "USD").precision(.fractionLength(4...6))) } ?? "Unpriced")
            LabeledContent("Tokens", value: "\(call.inputTokens.formatted()) in, \(call.outputTokens.formatted()) out")
            if call.cacheReadTokens + call.cacheCreationTokens > 0 {
                LabeledContent("Cache", value: "\(call.cacheReadTokens.formatted()) read, \(call.cacheCreationTokens.formatted()) written")
            }
            if let ms = call.durationMs { LabeledContent("Took", value: Took.text(ms: ms)) }
            DisclosureGroup("More") {
                Field("Stopped", call.stopReason)
                Field("Realm", call.realm)
                Field("Ref", call.ref)
                Field("Snapshot", call.snapshot)
                JSONBlock("Metadata", call.metadata)
            }
        }
    }

    private func response(_ call: UsageCallDetail) -> some View {
        Section("Response") {
            if let note = call.responseNote { Text(note).foregroundStyle(.secondary) }
            if let response = call.response {
                if let content = response.content {
                    ClippedTextView(content)
                } else if response.toolCalls.isEmpty {
                    Text("No text came back").foregroundStyle(.secondary)
                }
                if let thinking = response.thinking { DisclosureGroup("Thinking") { ClippedTextView(thinking) } }
                ForEach(Array(response.toolCalls.enumerated()), id: \.offset) { toolCall($0.element) }
            }
        }
    }

    private func toolCall(_ call: UsageCallDetail.ToolCall) -> some View {
        DisclosureGroup {
            JSONBlock("Asked", call.arguments)
            if let result = call.result {
                if let content = result.content { ClippedTextView(content, label: "Came back", code: true) } else { Text("Nothing came back").foregroundStyle(.secondary) }
                if result.attachments > 0 { Text("\(result.attachments) attachment\(result.attachments == 1 ? "" : "s")").foregroundStyle(.secondary) }
            } else {
                Text("No result recorded").foregroundStyle(.secondary)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(call.name ?? "A tool")
                    if call.result?.error == true { WardBadge(text: "error", color: .red) }
                }
                Text(["Tool call", call.result?.venue, call.result?.durationMs.map(Took.text(ms:))].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func prompt(_ call: UsageCallDetail) -> some View {
        Section("Prompt") {
            if let note = call.promptNote { Text(note).foregroundStyle(.secondary) }
            if let prompt = call.prompt {
                if let system = prompt.system { DisclosureGroup("System · \((system.text.count + system.more).formatted()) characters") { ClippedTextView(system) } }
                if let recall = prompt.recall { DisclosureGroup("Recalled memory") { ClippedTextView(recall) } }
                if let schema = prompt.schema { DisclosureGroup("Schema") { JSONBlock("Schema", schema) } }
                if !prompt.tools.isEmpty { DisclosureGroup("Tools offered · \(prompt.tools.count)") { Text(prompt.tools.joined(separator: ", ")).font(.subheadline) } }
                if let stages = prompt.stages { DisclosureGroup("Assembly stages") { JSONBlock("Stages", stages) } }
                // The last few are what it was answering; the rest a tap away.
                let messages = Array(prompt.messages.enumerated())
                let earlier = messages.count > 6 ? messages.count - 4 : 0
                if earlier > 0 {
                    DisclosureGroup("Earlier messages · \(earlier)") { ForEach(messages.prefix(earlier), id: \.offset) { message($0.element) } }
                }
                ForEach(messages.dropFirst(earlier), id: \.offset) { message($0.element) }
            }
        }
    }

    private func message(_ message: UsageCallDetail.Message) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(message.role == "tool" ? "Tool result" : JSONValue.label(message.role ?? "message")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if message.error { WardBadge(text: "error", color: .red) }
            }
            if let content = message.content { ClippedTextView(content, lines: 12) }
            ForEach(message.toolCalls, id: \.self) { Text("→ \($0)").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary) }
            if message.attachments > 0 { Text("\(message.attachments) attachment\(message.attachments == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private func others(_ title: String, _ calls: [UsageCall]) -> some View {
        if !calls.isEmpty {
            Section(title) {
                ForEach(calls) { other in
                    if other.id == id {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("This call").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            UsageCallRow(call: other)
                        }
                    } else {
                        NavigationLink(value: Route.usageCall(other.id)) { UsageCallRow(call: other) }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            call = try await session.reading { [id] in try await $0.usageCall(id) }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// Text that may be long, and may have been cut by hob: a few lines first
/// when asked, all of what came on a tap, and a word about what did not.
struct ClippedTextView: View {
    let content: ClippedText
    var label: String?
    var code = false
    var lines: Int?
    @State private var whole = false

    init(_ content: ClippedText, label: String? = nil, code: Bool = false, lines: Int? = nil) {
        self.content = content
        self.label = label
        self.code = code
        self.lines = lines
    }

    /// More than `lines` of them, or enough text to fill that many.
    private var long: Bool {
        guard let lines else { return false }
        return content.text.count > lines * 45 || content.text.split(separator: "\n", omittingEmptySubsequences: false).count > lines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let label { Text(label).font(.caption).foregroundStyle(.secondary) }
            Text(content.text)
                .font(code ? .system(.footnote, design: .monospaced) : .subheadline)
                .lineLimit(long && !whole ? lines : nil)
                .textSelection(.enabled)
            if long { Button(whole ? "Show less" : "Show all") { whole.toggle() }.font(.caption).buttonStyle(.borderless) }
            if content.more > 0, whole || !long {
                Text("\(content.more.formatted()) more characters are on hob's admin page").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
