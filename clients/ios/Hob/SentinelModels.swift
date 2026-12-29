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
    var release: GrantRelease?
}

// MARK: Releases

/// What lets an agent's words go down a realm once they have been read
/// (SENTINEL.md, "Releases"). On a grant; every field empty is none.
struct GrantRelease: Codable, Hashable {
    static let effects = ["review", "confirm"]

    /// The lowest realm it may release to.
    var downTo: String?
    /// Where a board with no screen yet lands.
    var `default`: String?
    var effect: String?
    var guidance: String?

    var isNone: Bool { (downTo ?? "").isEmpty }

    var summary: String {
        guard let downTo, !downTo.isEmpty else { return "None" }
        return "Down to \(downTo), \(effect == "confirm" ? "read by a person" : "read by the reviewer")"
    }
}

/// A request that went down a realm, or asked to: where from, where to, and
/// who read it. Mirrors sentinel_requests.release.
struct RequestRelease: Codable, Hashable {
    let from: String
    let to: String
    var sink: String?
    var effect: String?
    /// approve | deny | escalate | person
    var verdict: String?
    var rationale: String?
    var model: String?
    var recalledAt: String?
    var recalledBy: String?
    var recalledBecause: String?
    var takenDown: String?

    var crossing: String { "\(from) → \(to)" }
    var recalled: Bool { recalledAt != nil }

    var readBy: String? {
        switch verdict {
        case "person": return "A person"
        case "approve", "deny", "escalate": return ["The release reviewer", model].compactMap { $0 }.joined(separator: " · ")
        default: return nil
        }
    }
}

/// POST /v1/sentinel/requests/:id/recall.
struct ReleaseRecall: Encodable {
    var rationale: String?
}

/// One of the household's e-ink displays. Mirrors V1::DisplaysController#serialize.
struct HouseDisplay: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let model: String
    let roles: [String]
    let realm: String
    let status: String
    var owner: String?
    /// Who can see it, as the release reviewer is told.
    var audience: String?
    var releasedToBy: [Reach]?

    struct Reach: Decodable, Hashable {
        let grant: Int
        let agent: String
        let capability: String
    }
}

/// PATCH /v1/displays/:id. Blank clears it.
struct DisplayAudience: Encodable {
    var audience: String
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
    var release: GrantRelease?
    let createdAt: Date
    var history: [Change]?
    /// Only when read on its own: the realms, lowest first, and the
    /// capabilities this rule covers that land somewhere a release applies.
    var realms: [String]?
    var lands: [String]?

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
        var release: Move<GrantRelease>?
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
    /// With every field empty, the release is taken away.
    var release: GrantRelease?
    var rationale: String?

    var isEmpty: Bool { effect == nil && guidance == nil && constraints == nil && release == nil }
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
        var release: RequestRelease?
    }
}
