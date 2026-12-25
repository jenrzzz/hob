import Foundation

/// What a request would act on, as hob lays it out for a person to decide:
/// labelled facts, longer text, and files. Mirrors Sentinel::DecisionContext.card.
struct DecisionContext: Codable, Hashable {
    var facts: [Fact]
    var blocks: [Block]
    var files: [File]
    var warning: String?

    struct Fact: Codable, Hashable {
        let label: String
        let value: String
    }

    struct Block: Codable, Hashable {
        let label: String
        let text: String
        let code: Bool
    }

    struct File: Codable, Hashable, Identifiable {
        let index: Int
        let name: String
        var mediaType: String?
        var size: Int?
        var sha256: String?
        /// image | audio (the bytes can be fetched), text (see `excerpt`), or none.
        let preview: String
        var excerpt: String?
        var note: String?

        var id: Int { index }

        var facts: String {
            [mediaType, size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

/// The rule the agent already holds for a capability.
struct HeldGrant: Codable, Hashable {
    let id: Int
    let effect: String
    var guidance: String?
    var constraints: JSONValue?
    var bounds: String?
}

/// An agent's claim that a person already authorized what it asks.
struct AuthorizationClaim: Codable, Hashable {
    let quote: String?
    let status: String
    let spotChecked: Bool
}

struct DecidingCost: Codable, Hashable {
    let calls: Int
    let cost: Double
    /// What to filter usage by to see them. Absent from an older hob.
    var ref: String?

    var text: String {
        guard calls > 0 else { return "No model calls" }
        return "\(cost.formatted(.currency(code: "USD").precision(.fractionLength(4)))) over \(calls) model call\(calls == 1 ? "" : "s")"
    }
}

/// Another ask of the same capability by the same agent.
struct RelatedRequest: Codable, Hashable, Identifiable {
    let id: String
    var reason: String?
    let status: String
    var decidedBy: String?
    let createdAt: Date
}

// MARK: Grants

/// A rule: what happens when an agent asks for a capability. Mirrors
/// V1::Sentinel::PoliciesController#serialize; `history` only when read on its own.
struct Grant: Decodable, Identifiable, Hashable {
    static let effects = ["allow", "review", "confirm", "deny"]

    let id: Int
    var agent: String?
    let capability: String
    let effect: String
    var constraints: JSONValue?
    var limits: JSONValue?
    var guidance: String?
    let createdAt: Date
    var history: [Change]?

    struct Change: Decodable, Identifiable, Hashable {
        let id: String
        let source: String
        var petition: String?
        let by: String
        var rationale: String?
        let createdAt: Date
        var effect: Move<String>?
        var guidance: Move<String>?
        var constraints: Move<JSONValue>?
    }

    struct Move<Value: Decodable & Hashable>: Decodable, Hashable {
        var old: Value?
        var new: Value?
    }
}

/// POST /v1/sentinel/policies/:id/revise. What is left out stays as it is; a blank
/// guidance or an empty constraints object takes it away.
struct GrantChange: Encodable {
    var effect: String?
    var guidance: String?
    var constraints: JSONValue?
    var rationale: String?

    var isEmpty: Bool { effect == nil && guidance == nil && constraints == nil }
}

// MARK: History

struct HistoryFilter: Hashable {
    var agent = ""
    var capability = ""
    var status = ""
    var kind = ""

    var query: [URLQueryItem] {
        [("agent", agent), ("capability", capability), ("status", status), ("kind", kind)]
            .filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) }
    }

    var isEmpty: Bool { query.isEmpty }
}

struct HistoryPage: Decodable {
    var items: [Row]
    var next: String?
    let agents: [String]
    let capabilities: [String]
    let statuses: [String]

    struct Row: Decodable, Identifiable, Hashable {
        let kind: String
        let id: String
        let agent: String
        var capability: String?
        var about: String?
        let status: String
        var decidedBy: String?
        let createdAt: Date
    }
}
