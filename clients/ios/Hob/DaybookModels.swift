import Foundation

/// A person's day as hob put it together, and what they have turned on
/// (DAYBOOK.md).
struct Daybook: Decodable {
    /// Whose key this is.
    let person: String
    let settings: DaybookSettings
    let homeKnown: Bool
    /// Those that report which app is in front.
    let computers: [DaybookComputer]
    let entries: [DaybookEntry]
}

struct DaybookSettings: Codable, Equatable {
    /// Agents are told where they are and what they are doing now.
    var presence: Bool?
    /// Their days are written down, for granted agents to read.
    var log: Bool?
    /// The accounts linked, by name. Sent, one to link, or empty to unlink.
    var lastfm: String?
    var steam: String?
    /// Whether this hob has a key to ask each service with.
    var lastfmAvailable: Bool?
    var steamAvailable: Bool?
    /// Apps on their computers that are never recorded.
    var hiddenApps: [String]?
    /// The sites they visit are kept in the log, for them alone.
    var browsing: Bool?
    /// Sites that are never kept, with those under them.
    var hiddenSites: [String]?
}

struct DaybookComputer: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let platform: String
    var lastSeenAt: Date?
    /// When it last told of a browser.
    var browsedAt: Date?
}

/// Good once, on the computer it is typed on.
struct ComputerCode: Decodable {
    let code: String
    let expiresAt: Date
}
struct ComputerRemoved: Decodable { let removed: Int }

struct DaybookEntry: Decodable, Identifiable, Hashable {
    let id: String
    let kind: String
    let from: Date
    var to: Date?
    let minutes: Int
    var place: String?
    var activity: String?
    /// The songs of a stretch of music, the apps used on a computer, each "Safari 12 min", or the sites visited.
    var details: [String]?
    var distanceM: Double?
    var corrected: Bool?
    /// Where, for its own person only.
    var at: DaybookPlace?
}

struct DaybookPlace: Decodable, Hashable {
    let id: String
    var name: String?
    let home: Bool
    let `private`: Bool
    let latitude: Double
    let longitude: Double
    let radius: Double
}

struct DaybookPlaceChange: Encodable {
    struct Fields: Encodable {
        /// Empty takes the name away.
        let name: String
        let home: Bool
        let `private`: Bool
        let radius: Double
    }
    let place: Fields
}

struct DaybookCorrection: Encodable {
    struct Fields: Encodable {
        var label: String?
        var activity: String?
        var from: String?
        var to: String?
    }
    let entry: Fields
}

/// Moving, exercising or sleeping: everything of one kind the phone knows of
/// one stretch of time, in place of what it said of it before.
struct DaybookReport: Encodable {
    struct Span: Encodable, Equatable {
        let activity: String
        let from: String
        let to: String
        var distance: Double?
    }

    /// hob's most in one report (Daybook::SPANS_LIMIT).
    static let limit = 1000

    let person: String
    let kind: String
    let from: String
    let to: String
    let spans: [Span]
}

struct DaybookReceipt: Decodable { let spans: Int }
struct DaybookRemoved: Decodable { let removed: String }
struct DaybookDeleted: Decodable { let deleted: Int }

/// Whether the person can be interrupted, said to situation (SITUATION.md).
struct AvailabilityReport: Encodable {
    struct Observation: Encodable {
        struct Value: Encodable { let state: String }
        var kind = "availability"
        let value: Value
        var realm = "personal"
        var basis = "sensed"
        let ttl: Int
    }
    let observations: [Observation]
}

struct SituationEnding: Encodable { let kind: String }
