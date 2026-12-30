import CoreGraphics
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

/// One of the household's e-ink displays. Mirrors Displays::Report.display:
/// the list is brief, and one display alone carries its rotation, posts and boards.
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
    var width: Int?
    var height: Int?
    /// How far clockwise it is turned from the way it left the box: 0, 90, 180 or 270.
    var rotate: Int?
    /// The inks it is drawn in, and the ones it may be set to. A page in a browser has neither.
    var palette: String?
    var palettes: [String]?
    var maxSleep: Int?
    var lastSeenAt: Date?
    var batteryMv: Int?
    var rssi: Int?
    var firmware: String?
    var nextWakeAt: Date?
    /// Whether this key may see what is on it: its realm is not above the key's.
    var open: Bool?
    var showing: Showing?
    var rotation: [Slot]?
    var posts: [Post]?
    /// The boards it could show: those at or below its realm.
    var boards: [Board]?

    var isScreen: Bool { roles.contains("screen") }
    /// Width over height, as the picture is drawn upright.
    var aspect: CGFloat { CGFloat(max(width ?? 800, 1)) / CGFloat(max(height ?? 480, 1)) }

    struct Reach: Decodable, Hashable {
        let grant: Int
        let agent: String
        let capability: String
    }

    /// What is up now.
    struct Showing: Decodable, Hashable {
        let title: String
        let source: String
        /// board, post, clock or setup.
        let kind: String
        var board: String?
        /// The post that put it up, when one did.
        var post: String?
        let remaining: Int
        /// From the rotation, so there is a next board.
        let rotates: Bool
        /// The digest of the picture drawn for it, when one is.
        var frame: String?
    }

    /// One slot of the rotation. Sent back whole to change it; hob keeps
    /// board, seconds, when, until and by.
    struct Slot: Codable, Hashable {
        var board: String
        var seconds: Int
        var when: Window?
        var until: String?
        var by: String?
        var kind: String?
        var missing: Bool?
        var open: Bool?
        var on: Bool?
    }

    /// The window of the week a slot is in: days it opens on, and HH:MM
    /// times in the household's zone. From after to runs overnight.
    struct Window: Codable, Hashable {
        var days: [String]?
        var from: String?
        var to: String?

        static let days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

        var words: String {
            let times = from.flatMap { from in to.map { "\(from)–\($0)" } }
            let named = days.map { chosen -> String in
                switch Set(chosen) {
                case Set(Self.days): return "every day"
                case Set(Self.days.prefix(5)): return "weekdays"
                case Set(Self.days.suffix(2)): return "weekends"
                default: return Self.days.filter(chosen.contains).joined(separator: " ")
                }
            }
            return [named, times].compactMap { $0 }.joined(separator: ", ")
        }
    }

    struct Post: Decodable, Hashable, Identifiable {
        let id: String
        let title: String
        let role: String
        let priority: String
        let realm: String
        var author: String?
        /// markdown, html, image, url or board.
        var content: String?
        let until: Date
    }

    struct Board: Decodable, Hashable, Identifiable {
        let name: String
        let kind: String
        let realm: String
        var owner: String?
        var id: String { name }
    }
}

/// Something a screen can show. Mirrors Displays::Report.board.
struct DisplayBoard: Decodable, Hashable, Identifiable {
    let name: String
    let kind: String
    let realm: String
    var owner: String?
    var staleAfter: Int?
    /// Without picture bytes.
    var config: JSONValue?
    var inRotations: [String]?
    /// The screens that could show it, and so draw it.
    var screens: [Screen]?
    var updatedAt: Date?
    var id: String { name }

    struct Screen: Decodable, Hashable, Identifiable {
        let id: String
        let name: String
    }
}

/// PATCH /v1/displays/:id. Blank clears it.
struct DisplayAudience: Encodable {
    var audience: String
}

/// PATCH /v1/displays/:id: how the device is set. Only what is given changes.
struct DisplaySettings: Encodable {
    var rotate: Int?
    var palette: String?
    var maxSleep: Int?
}

extension HouseDisplay {
    static let turns: [(degrees: Int, words: String)] = [
        (0, "As it left the box"), (90, "Quarter turn clockwise"), (180, "Upside down"), (270, "Quarter turn anticlockwise"),
    ]
    static let sleeps = [60, 120, 300, 600, 900, 1800, 3600, 6 * 3600, 24 * 3600]

    static func inks(_ palette: String) -> String {
        switch palette {
        case "bw": "Black and white"
        case "grey4": "4 greys"
        case "grey16": "16 greys"
        case "bwry": "Black, white, red, yellow"
        default: palette
        }
    }

    static func sleep(_ seconds: Int) -> String {
        if seconds < 3600 { return "\(seconds / 60) min" }
        return seconds % 3600 == 0 ? "\(seconds / 3600) h" : String(format: "%.1f h", Double(seconds) / 3600)
    }
}

/// PUT /v1/displays/:id/rotation: the whole of it, in order.
struct DisplayRotation: Encodable {
    var rotation: [HouseDisplay.Slot]
}

/// POST /v1/displays/:id/show: a board, up for a while instead of the rotation.
struct DisplayShow: Encodable {
    var board: String
    var ttl: Int
}

/// DELETE /v1/display_boards/:name.
struct DisplayBoardDeleted: Decodable {
    let deleted: String
}

/// Seconds as a person says them: 30 s, 5 min, 2 h.
func span(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds) s" }
    let (unit, each) = seconds < 3600 ? ("min", 60.0) : ("h", 3600.0)
    let value = (Double(seconds) / each * 10).rounded() / 10
    return "\(value == value.rounded() ? String(Int(value)) : String(value)) \(unit)"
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
