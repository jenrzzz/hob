import AppIntents
import Foundation

// Hob in Shortcuts, Siri, Spotlight and the Action Button: what a person does
// most without wanting the app open. Each runs in the background with the
// app's own key, so it does what that person may do and nothing else.

/// What Siri says, or Shortcuts shows, when one of these cannot be done.
struct ShortcutFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// hob, for a shortcut: its own words when it refuses, and a plain line when
/// the phone was never signed in or cannot reach it.
@MainActor
func withHob<T>(_ work: (HobClient) async throws -> T) async throws -> T {
    guard Session.shared.isConfigured else { throw ShortcutFailure(message: "Open Hob and sign in first.") }
    do {
        return try await Session.shared.reading(work)
    } catch let failure as HobClient.Failure {
        throw ShortcutFailure(message: failure.message)
    } catch let error as URLError {
        throw ShortcutFailure(message: "Hob could not be reached: \(error.localizedDescription)")
    }
}

private func trimmed(_ text: String?) -> String {
    (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: Capture a todo

struct CaptureTodoIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture a Todo"
    static let description = IntentDescription(
        "Adds a todo to your inbox on your household's hob.", categoryName: "Todos", searchKeywords: ["task", "inbox", "remind"]
    )

    @Parameter(title: "Todo", requestValueDialog: "What needs doing?") var what: String
    @Parameter(title: "Note", inputOptions: String.IntentInputOptions(multiline: true)) var note: String?
    @Parameter(title: "Flagged", default: false) var flagged: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Capture \(\.$what)") {
            \.$note
            \.$flagged
        }
    }

    /// The todo's id on hob.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let title = trimmed(what)
        guard !title.isEmpty else { throw $what.needsValueError("What needs doing?") }
        let notes = trimmed(note)
        let draft = TodoDraft(title: title, notes: notes.isEmpty ? nil : notes, flagged: flagged ? true : nil)
        let todo = try await withHob { try await $0.capture(draft) }
        return .result(value: todo.id, dialog: "Captured.")
    }
}

// MARK: Ask an agent

struct AskAgentIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask an Agent"
    static let description = IntentDescription(
        "Queues a mission for one of your household's agents. The first line is its title.",
        categoryName: "Agents", searchKeywords: ["mission", "delegate"]
    )

    @Parameter(title: "Agent", optionsProvider: AgentOptions()) var agent: String
    @Parameter(
        title: "Ask", inputOptions: String.IntentInputOptions(multiline: true), requestValueDialog: "What should they do?"
    ) var ask: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask \(\.$agent) to \(\.$ask)")
    }

    /// The mission's id.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let name = trimmed(agent)
        let text = trimmed(ask)
        guard !name.isEmpty else { throw $agent.needsValueError("Which agent?") }
        guard !text.isEmpty else { throw $ask.needsValueError("What should they do?") }
        let draft = MissionDraft(assignee: name, title: Self.title(from: text), brief: text, attachments: [])
        let mission = try await withHob { try await $0.createMission(draft) }
        UserDefaults.standard.set(name, forKey: "lastAssignee")
        return .result(value: mission.id, dialog: "Queued for \(mission.assignee).")
    }

    /// The ask's first line, as the share sheet titles a mission.
    static func title(from ask: String) -> String {
        let first = ask.split(whereSeparator: \.isNewline).first.map(String.init) ?? ask
        return first.count > 80 ? String(first.prefix(79)) + "…" : first
    }
}

/// The household's agents, whoever was asked last first. Where the list of
/// principals cannot be read, whoever recent missions went to.
struct AgentOptions: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] {
        try await withHob { client in
            let recent = ((try? await client.missions()) ?? []).map(\.assignee)
            var names = recent
            if let list = try? await client.principals() {
                names = list.principals.filter { $0.kind == "agent" && $0.frozenAt == nil }.map(\.name)
            }
            let last = UserDefaults.standard.string(forKey: "lastAssignee")
            let order = ([last].compactMap { $0 } + recent)
            var seen = Set<String>()
            let first = order.filter { names.contains($0) && seen.insert($0).inserted }
            return first + names.filter { seen.insert($0).inserted }
        }
    }
}

// MARK: Record a number

struct RecordMetricIntent: AppIntent {
    static let title: LocalizedStringResource = "Record a Number"
    static let description = IntentDescription(
        "Adds a reading, timed now, to one of the metrics your household counts.",
        categoryName: "Metrics", searchKeywords: ["metric", "log", "count", "track"]
    )

    @Parameter(title: "Metric") var metric: MetricEntity
    @Parameter(title: "Number", requestValueDialog: "How much?") var value: Double
    @Parameter(title: "Note") var note: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Record \(\.$value) for \(\.$metric)") {
            \.$note
        }
    }

    /// The number, as it was recorded.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard value.isFinite else { throw $value.needsValueError("How much?") }
        let said = trimmed(note)
        let point = MetricReading.Point(value: value, note: said.isEmpty ? nil : said, source: "shortcut")
        let reading = MetricReading(metric: metric.id, points: [point])
        _ = try await withHob { try await $0.record(reading) }
        let amount = [value.formatted(), metric.unit].filter { !$0.isEmpty }.joined(separator: " ")
        return .result(value: value, dialog: "\(metric.title): \(amount).")
    }
}

/// A metric hob keeps, known to Shortcuts by its name.
struct MetricEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    static let defaultQuery = MetricQuery()

    /// Its name on hob, which is how a report says which.
    let id: String
    let title: String
    let unit: String

    var displayRepresentation: DisplayRepresentation {
        unit.isEmpty ? DisplayRepresentation(title: "\(title)") : DisplayRepresentation(title: "\(title)", subtitle: "\(unit)")
    }

    init(_ metric: Metric) {
        id = metric.name
        title = metric.title
        unit = metric.unit
    }
}

/// Every metric in sight that still counts. One that has since been retired
/// still resolves, so a shortcut that names it gets hob's reason, not a blank.
struct MetricQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [MetricEntity] {
        try await all(retired: true).filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [MetricEntity] {
        try await all().filter { $0.title.localizedCaseInsensitiveContains(string) || $0.id.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [MetricEntity] {
        try await all()
    }

    @MainActor
    private func all(retired: Bool = false) async throws -> [MetricEntity] {
        try await withHob { try await $0.metrics() }.metrics
            .filter { retired || $0.retiredAt == nil }
            .map(MetricEntity.init)
    }
}

// MARK: What's waiting

struct WaitingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Waiting"
    static let description = IntentDescription(
        "Says what your household's agents are waiting on a person to decide, and how many.",
        categoryName: "Sentinel", searchKeywords: ["inbox", "pending", "requests"]
    )

    /// How many.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let lines = try await withHob { client in
            async let petitions = client.petitions()
            async let requests = client.requests()
            let asked = try await requests.filter(\.needsPerson).map { (at: $0.createdAt, line: "\($0.agent) asks for \($0.capability)") }
            let petitioned = try await petitions.filter(\.needsPerson).map {
                (at: $0.createdAt, line: "\($0.agent) petitions for \($0.capability ?? "a capability")")
            }
            return (asked + petitioned).sorted { $0.at > $1.at }.map(\.line)
        }
        guard let first = lines.first else { return .result(value: 0, dialog: "Nothing is waiting on you.") }
        let named = lines.prefix(3).joined(separator: ", ")
        let more = lines.count > 3 ? ", and \(lines.count - 3) more" : ""
        let dialog: IntentDialog = lines.count == 1 ? "One thing is waiting: \(first)." : "\(lines.count) things are waiting: \(named)\(more)."
        return .result(value: lines.count, dialog: dialog)
    }
}

// MARK: Without setting anything up

/// What Siri and Spotlight offer from the day the app is installed.
struct HobShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureTodoIntent(),
            phrases: ["Capture in \(.applicationName)", "Add a todo in \(.applicationName)", "Tell \(.applicationName) to remember something"],
            shortTitle: "Capture a Todo", systemImageName: "tray.and.arrow.down"
        )
        AppShortcut(
            intent: WaitingIntent(),
            phrases: ["What's waiting in \(.applicationName)", "Ask \(.applicationName) what's waiting"],
            shortTitle: "What's Waiting", systemImageName: "bell.badge"
        )
        AppShortcut(
            intent: AskAgentIntent(),
            phrases: ["Ask an agent in \(.applicationName)", "Send a mission with \(.applicationName)"],
            shortTitle: "Ask an Agent", systemImageName: "paperplane"
        )
        AppShortcut(
            intent: RecordMetricIntent(),
            phrases: ["Record a number in \(.applicationName)", "Log a number in \(.applicationName)"],
            shortTitle: "Record a Number", systemImageName: "number"
        )
    }
}
