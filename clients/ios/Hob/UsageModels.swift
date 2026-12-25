import Foundation

// MARK: Usage

/// What the usage screen is looking at. Every key in `filters` is one of
/// hob's own filter names (UsageEvent::Report::FILTER_DIMS).
struct UsageQuery: Hashable {
    var period = "7d"
    var group = "operation"
    var metric = "cost"
    var from: String?
    var to: String?
    var filters: [String: String] = [:]

    var isNarrowed: Bool { from != nil || !filters.isEmpty }

    var items: [URLQueryItem] {
        var items = [URLQueryItem(name: "period", value: period), URLQueryItem(name: "group", value: group), URLQueryItem(name: "metric", value: metric)]
        if let from, let to { items += [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to)] }
        return items + filters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    }

    /// Follow this value, or stop following it.
    mutating func toggle(_ dim: String, _ value: String) {
        filters[dim] = filters[dim] == value ? nil : value
    }

    mutating func toggle(_ bucket: UsageReport.Bucket) {
        (from, to) = from == bucket.from ? (nil, nil) : (bucket.from, bucket.to)
    }

    mutating func clear() {
        (from, to, filters) = (nil, nil, [:])
    }
}

struct UsageReport: Decodable {
    let unit: String
    /// What it is narrowed to, in words.
    var label: String?
    let periods: [Choice]
    let groups: [Choice]
    let statuses: [Choice]
    let series: [Series]
    let buckets: [Bucket]
    let stats: Totals
    let breakdowns: [Breakdown]
    let unpricedModels: [String]

    struct Choice: Decodable, Hashable {
        let key: String
        let label: String
    }

    struct Series: Decodable, Identifiable {
        let key: String
        let name: String
        /// Which of the eight colors; 0 is everything else.
        let slot: Int
        let total: Double

        var id: String { key }
    }

    struct Bucket: Decodable, Identifiable {
        let from: String
        let to: String
        let label: String
        let longLabel: String
        let calls: Int
        let values: [String: Double]

        var id: String { from }
        var total: Double { values.values.reduce(0, +) }
    }

    struct Totals: Decodable {
        let calls: Int
        let refused: Int
        let empty: Int
        let failed: Int
        let cost: Double
        let inputTokens: Int
        let outputTokens: Int
        let cacheReadTokens: Int
        var avgDurationMs: Int?
        let unpriced: Int
    }

    struct Breakdown: Decodable, Identifiable {
        let dim: String
        let label: String
        let rows: [Row]

        var id: String { dim }

        struct Row: Decodable, Identifiable {
            let key: String
            let name: String
            let calls: Int
            var cost: Double?
            var tokens: Int?
            var refused: Int?
            var failed: Int?
            var avgDurationMs: Int?

            var id: String { key }
        }
    }
}

struct UsageCalls: Decodable {
    let calls: [UsageCall]
    var next: String?
}

/// One line of the ledger.
struct UsageCall: Decodable, Identifiable, Hashable {
    let id: String
    let at: Date
    var operation: String?
    var role: String?
    var model: String?
    var surface: String?
    var who: String?
    let status: String
    let tokens: Int
    var cost: Double?
    var durationMs: Int?
    let tools: [String]
    var error: String?
}

/// Text hob may have cut; `more` is how many characters are not here.
struct ClippedText: Decodable, Hashable {
    let text: String
    let more: Int
}

/// Everything kept about one call (UsageEvent::Detail).
struct UsageCallDetail: Decodable {
    let id: String
    let at: Date
    var operation: String?
    var role: String?
    var model: String?
    var provider: String?
    var surface: String?
    var who: String?
    let status: String
    var error: String?
    var stopReason: String?
    var ref: String?
    var realm: String?
    var snapshot: String?
    var cost: Double?
    var durationMs: Int?
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheCreationTokens: Int
    var metadata: JSONValue?
    var response: Response?
    var responseNote: String?
    var prompt: Prompt?
    var promptNote: String?
    let attempts: [UsageCall]
    let related: [UsageCall]

    struct Response: Decodable {
        var content: ClippedText?
        var thinking: ClippedText?
        let toolCalls: [ToolCall]
    }

    struct ToolCall: Decodable {
        var id: String?
        var name: String?
        var arguments: JSONValue?
        var result: Result?

        struct Result: Decodable {
            var content: ClippedText?
            let venue: String
            let error: Bool
            var durationMs: Int?
            let attachments: Int
        }
    }

    struct Prompt: Decodable {
        var system: ClippedText?
        var recall: ClippedText?
        var schema: JSONValue?
        var stages: JSONValue?
        let tools: [String]
        let messages: [Message]
    }

    struct Message: Decodable {
        var role: String?
        var toolCallId: String?
        let error: Bool
        var content: ClippedText?
        let toolCalls: [String]
        let attachments: Int
    }
}

// MARK: The forge

struct ForgeList: Decodable {
    let missions: [ForgeMission]
    var next: String?
    let kinds: [String]
    let statuses: [String]
}

struct ForgeMission: Decodable, Identifiable {
    let id: String
    let title: String
    let kind: String
    let status: String
    let createdAt: Date
    var seconds: Int?
    var cost: Double?
    let sessions: Int
}

/// What it was handed, what it reported, and its Claude Code sessions.
struct ForgeMissionDetail: Decodable {
    let id: String
    let title: String
    let kind: String
    let status: String
    let createdAt: Date
    var seconds: Int?
    var cost: Double?
    let realm: String
    let attempts: Int
    var createdBy: String?
    var error: String?
    var summary: String?
    let links: [URL]
    var report: JSONValue?
    var payload: JSONValue?
    /// The session itself, rather than one of its subagents'.
    var firstSession: String?
    let sessions: [ForgeSession]
}

struct ForgeSession: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let side: Bool
    let attempt: Int
    let lines: Int
    let bytes: Int
}

struct ForgeSteps: Decodable {
    let steps: [ForgeStep]
    let total: Int
    /// Lines of bookkeeping left out.
    let skipped: Int
    var next: Int?
}

/// One thing that happened: said to it, said by it, thought, or a tool call.
struct ForgeStep: Decodable, Identifiable {
    let index: Int
    let kind: String
    let side: Bool
    var name: String?
    var text: String?
    var more: Int?
    var headline: String?
    var input: JSONValue?
    var result: String?
    var failed: Bool?

    var id: Int { index }
}
