import Foundation

/// Any JSON value: arguments, specs, results. Shown, never interpreted.
enum JSONValue: Codable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    var any: Any {
        switch self {
        case .string(let value): return value
        case .number(let value): return value == value.rounded() && abs(value) < 1e15 ? Int(value) : value
        case .bool(let value): return value
        case .null: return NSNull()
        case .array(let value): return value.map(\.any)
        case .object(let value): return value.mapValues(\.any)
        }
    }

    var isEmpty: Bool {
        switch self {
        case .null: return true
        case .string(let value): return value.isEmpty
        case .array(let value): return value.isEmpty
        case .object(let value): return value.isEmpty
        default: return false
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let value) = self { return value[key] }
        return nil
    }

    var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .number, .bool: return pretty
        default: return nil
        }
    }

    /// A string, or a list of them a line each (a spec's acceptance is either).
    var lines: String? {
        if case .array(let items) = self { return items.map { "• \($0.pretty)" }.joined(separator: "\n") }
        return stringValue
    }

    /// Pretty-printed JSON, for the arguments and spec blocks.
    var pretty: String {
        if case .string(let value) = self { return value }
        guard JSONSerialization.isValidJSONObject(any) || !(self.isContainer),
              let data = try? JSONSerialization.data(withJSONObject: any, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8)
        else { return "\(any)" }
        return text
    }

    private var isContainer: Bool {
        switch self {
        case .array, .object: return true
        default: return false
        }
    }
}

/// An agent asking for a capability it does not have (SENTINEL.md,
/// "Petitions and the forge"). Mirrors V1::Sentinel::PetitionsController#serialize.
struct Petition: Codable, Identifiable, Hashable {
    let id: String
    let agent: String
    let want: String
    var capability: String?
    var arguments: JSONValue?
    var reason: String?
    let realm: String
    var status: String
    var action: String?
    var decidedBy: String?
    var rationale: String?
    var decider: String?
    var effect: String?
    var spec: JSONValue?
    var policy: Int?
    var mission: String?
    var pullRequest: String?
    var error: String?
    var onMission: String?
    var review: JSONValue?
    let createdAt: Date
    var decidedAt: Date?
    var settledAt: Date?
    // Only when read on its own (PetitionsController#detail).
    var surface: String?
    var usage: DecidingCost?
    var held: HeldGrant?

    /// A person can decide a pending petition, and re-dispatch or deny a failed build.
    var needsPerson: Bool { status == "pending" || status == "failed" }

    /// The steward's spec limits what the capability may be used for.
    var proposesBounds: Bool {
        ["constraints", "limits", "guidance"].contains { spec?[$0]?.isEmpty == false }
    }

    /// What the steward would have done, when it referred instead.
    var recommendation: String? { review?["verdict"]?.stringValue }
}

/// An agent's ask at the sentinel. Mirrors V1::Sentinel::RequestsController#serialize.
struct SentinelRequest: Codable, Identifiable, Hashable {
    let id: String
    let agent: String
    let capability: String
    var arguments: JSONValue?
    var reason: String?
    let realm: String
    var status: String
    var decision: String?
    var decidedBy: String?
    var rationale: String?
    var decider: String?
    var review: JSONValue?
    var result: JSONValue?
    var error: String?
    var mission: String?
    var onMission: String?
    let createdAt: Date
    var decidedAt: Date?
    var executedAt: Date?
    // Only when read on its own (RequestsController#detail).
    var surface: String?
    var context: DecisionContext?
    var grant: HeldGrant?
    var claim: AuthorizationClaim?
    var usage: DecidingCost?
    var related: [RelatedRequest]?
    /// It went down a realm, or asks to (SENTINEL.md, "Releases").
    var release: RequestRelease?
    var canRecall: Bool?

    var needsPerson: Bool { status == "pending" }
}

/// Work queued for an agent. Mirrors V1::MissionsController#serialize, in part.
struct Mission: Decodable, Identifiable, Hashable {
    let id: String
    let assignee: String
    let title: String
    let realm: String
    var status: String
    var attachments: [MissionAttachment]?
    let createdAt: Date
}

struct MissionAttachment: Decodable, Hashable {
    let digest: String
    let mediaType: String
    let size: Int
}

/// POST /v1/missions. Without a realm hob queues it where the assignee can see it.
struct MissionDraft: Encodable {
    var assignee: String
    var title: String
    var brief: String?
    var attachments: [ImageBlock]
}

/// An image as hob's content blocks carry one: base64 bytes and their type.
struct ImageBlock: Encodable {
    var type = "image"
    var mediaType: String
    var data: String
}

struct DeviceRecord: Codable, Hashable {
    let id: Int
    let token: String
    let environment: String
    var name: String?
    var lastPushedAt: Date?
    var pushConfigured: Bool?
}

struct AppSessionRequest: Encodable {
    var code: String
    var codeVerifier: String
}

/// A key minted for this phone by the browser sign-in.
struct AppSession: Decodable {
    let key: String
    let principal: String
    let surface: String
    let clearance: String
}

struct DeviceRegistration: Encodable {
    var token: String
    var environment: String
    var name: String
    var appVersion: String
    var platform = "ios"
}

struct PetitionDecision: Encodable {
    var decision: String            // grant | build | deny
    var capability: String?
    var effect: String?
    var guidance: String?
    var constraints: JSONValue?
    var unbounded: Bool?
    var rationale: String?
}

struct RequestDecision: Encodable {
    var decision: String            // allow | deny
    var rationale: String?
    /// With deny, on a spot-checked claim: the person never said what the agent quoted.
    var fabricated: Bool?
}

struct PingResult: Decodable {
    var sent: Bool
    var error: String?
}

enum Tab: Hashable {
    case inbox, overview, ward, more
}

/// Where a notification or a row leads.
enum Route: Hashable {
    case petition(String)
    case request(String)
    case ward
    case wardRun(String)
    case wardFinding(String)
    case wardThreat(String)
    case grants
    case grant(Int)
    case displays
    case display(String)
    case displayBoards
    /// A board, drawn for one screen when it is reached from that screen.
    case displayBoard(name: String, display: String?)
    case history
    case people
    case contacts
    case loop(PeopleLoop)
    case person(String)
    case records
    case health
    case location
    case daybook
    case collection(String)
    case principals
    case principal(Int)
    case goferKeys
    case heraldKeys
    case usage(UsageQuery)
    case usageCall(String)
    case forge
    case forgeMission(String)
    case forgeSession(mission: String, session: ForgeSession)
    case settings

    /// The tab it opens in, from a notification or a link.
    var tab: Tab {
        switch self {
        case .petition, .request: return .inbox
        case .ward, .wardRun, .wardFinding, .wardThreat: return .ward
        case .grants, .grant, .displays, .display, .displayBoards, .displayBoard, .history, .people, .contacts, .loop, .person, .records, .health, .location, .daybook, .collection,
             .principals, .principal, .goferKeys, .heraldKeys, .usage, .usageCall, .forge, .forgeMission, .forgeSession, .settings: return .more
        }
    }

    init?(kind: String, id: String) {
        switch kind {
        case "petition": self = .petition(id)
        case "request": self = .request(id)
        case "ward-run": self = .wardRun(id)
        case "ward-finding": self = .wardFinding(id)
        case "ward-threat": self = .wardThreat(id)
        case "grant":
            guard let number = Int(id) else { return nil }
            self = .grant(number)
        default: return nil
        }
    }
}
