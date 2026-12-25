import Foundation

/// Something a ward check reports, across runs (WARD.md). Mirrors
/// WardFinding#as_json_for_ward; `notes` comes only with one opened by id.
struct WardFinding: Decodable, Identifiable, Hashable {
    let id: String
    let check: String
    let level: String               // fail | error | warn
    let subject: String
    let message: String
    var state: String               // open | acknowledged | resolved
    let occurrences: Int
    let firstSeenAt: Date
    let lastSeenAt: Date
    var resolvedAt: Date?
    var acknowledgedBy: String?
    var ackNote: String?
    var ackUntil: Date?
    var notes: [WardNote]?

    var isOpen: Bool { state == "open" }

    /// The message without the subject it starts with, which the row shows apart.
    var detail: String {
        let prefix = subject + ": "
        return message.hasPrefix(prefix) ? String(message.dropFirst(prefix.count)) : message
    }
}

struct WardNote: Decodable, Identifiable, Hashable {
    let id: String
    let subject: String
    let body: String
    var author: String?
    let createdAt: Date
}

/// What the ward made of a run: the notification's text.
struct WardTriage: Decodable, Hashable {
    var run: String?                // only in the status's latest triage
    var at: Date?
    var severity: String?
    var headline: String?
    var summary: String?
    var nextSteps: [String]?
}

/// One posted report and what it changed. Mirrors WardRun#as_json_for_ward.
struct WardRun: Decodable, Identifiable, Hashable {
    struct Changes: Decodable, Hashable {
        var new: [WardFinding]
        var reopened: [WardFinding]
        var resolved: [WardFinding]
        var expiredAcks: [WardFinding]
    }

    let id: String
    let check: String
    let sweep: Bool
    let complete: Bool
    let summary: String
    var triage: WardTriage?
    var changes: Changes
    let createdAt: Date

    /// What this run raised that is still waiting for a person.
    var open: [WardFinding] { (changes.new + changes.reopened + changes.expiredAcks).filter(\.isOpen) }
}

struct WardCheck: Decodable, Identifiable, Hashable {
    let slug: String
    var description: String?
    let enabled: Bool
    var onDemand: Bool?
    let stale: Bool
    var lastCompletedAt: Date?
    let open: Int
    let acknowledged: Int

    var id: String { slug }
}

struct WardStatus: Decodable, Hashable {
    var checks: [WardCheck]
    var threats: [WardThreat]?
    var triage: WardTriage?

    var openCount: Int { checks.reduce(0) { $0 + $1.open } }
    var overdue: Bool { checks.contains { $0.enabled && $0.stale } }
    var needsLooking: Bool { openCount > 0 || overdue }
}

/// A risk the ward was told about (THREATS.md). The status lists carry the
/// first few fields; one opened by id has the rest.
struct WardThreat: Decodable, Identifiable, Hashable {
    struct Affected: Decodable, Hashable {
        var name: String?
        var component: String?
        var version: String?
        var verdict: String?
        var exposure: String?

        var line: String { [name, component, version, verdict, exposure].compactMap { $0 }.joined(separator: " · ") }
    }

    /// An action waiting for a person's word.
    struct Proposal: Decodable, Identifiable, Hashable {
        let id: String
        let title: String
        var detail: String?
        var blastRadius: String?
        let state: String
        var decidedBy: String?
        var note: String?
    }

    let id: String
    let kind: String
    let title: String
    var status: String
    var cveIds: [String]?
    var assessedSeverity: String?
    var confidence: String?
    var component: String?
    var affected: [Affected]?
    var proposals: [Proposal]?
    var resolution: JSONValue?
    let updatedAt: Date

    var statusText: String { status.replacingOccurrences(of: "_", with: " ") }
}

struct WardAcknowledgement: Encodable {
    var ids: [String]
    var note: String?
    var until: String?
}

struct WardDecision: Encodable {
    var note: String?
}

/// POST /v1/ward/checks/:slug/run
struct WardCheckRun: Decodable {
    let mission: String
    let queuedBefore: Bool
}
