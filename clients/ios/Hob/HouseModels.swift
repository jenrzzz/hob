import Foundation

// MARK: People (PEOPLE.md)

struct PeopleList: Decodable {
    let people: [Row]
    let matched: Int
    /// What someone may be added in with this key, lowest first.
    var realms: [String]?

    struct Row: Decodable, Identifiable, Hashable {
        let id: String
        let displayName: String
        var circles: [String]?
        var automated: Bool?
        let openLoops: Int
        var contact: Contact?
    }
}

struct PersonName: Decodable, Hashable, Identifiable {
    let id: String
    let displayName: String
}

/// How often someone is heard from, and whether they have gone quiet.
struct Contact: Decodable, Hashable {
    var lastInboundAt: Date?
    var lastOutboundAt: Date?
    var lastContactAt: Date?
    var expectedDays: Int?
    var quiet: Bool?
}

/// Something open between the household and someone: a text unanswered, a promise.
struct PeopleLoop: Decodable, Identifiable, Hashable {
    let id: String
    var person: PersonName?
    var group: Group?
    let kind: String
    var channel: String?
    var summary: String?
    let state: String
    let ageDays: Int
    var snoozedUntil: Date?
    var whose: String?
    let realm: String

    struct Group: Decodable, Hashable { let name: String }

    var who: String { person?.displayName ?? group?.name ?? "Someone" }
}

struct PeopleLoops: Decodable {
    let loops: [PeopleLoop]
    let matched: Int
}

/// The brief an agent would read about someone.
struct PersonBrief: Decodable {
    let person: Person
    let contact: Contact
    let upcomingDates: [Upcoming]
    let groups: [PeopleLoop.Group]
    let mutual: [PersonName]
    let openLoops: [PeopleLoop]
    let notes: [Note]
    let recentEvents: [Event]
    let mergedFrom: [String]

    struct Person: Decodable {
        let id: String
        let displayName: String
        let names: [String]
        let handles: [Handle]
        var automated: Bool?
        var cadenceDays: Int?
        let realm: String
        var whose: String?
    }

    struct Handle: Decodable, Hashable {
        let address: String
        var label: String?
        var opensLoops: Bool?
    }

    struct Upcoming: Decodable, Hashable {
        let kind: String
        let next: String
        let inDays: Int
    }

    struct Note: Decodable, Identifiable {
        let id: String
        let body: String
        let by: Author
        var at: Date?
        let realm: String

        struct Author: Decodable { var principal: String? }
    }

    struct Event: Decodable, Identifiable {
        let id: String
        var at: Date?
        let kind: String
        var direction: String?
        var channel: String?
        var summary: String?
        var source: Source?

        struct Source: Decodable {
            var kind: String?
            var by: String?
        }
    }
}

/// A change to an open loop: only what is set is sent.
struct LoopChange: Encodable {
    var summary: String?
    var kind: String?
    /// When to bring it back.
    var until: Until?

    enum Until: Encodable {
        /// When that day begins on this phone, wherever the household is.
        case day(Date)
        case now

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .day(let day): try container.encode(ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: day)))
            case .now: try container.encodeNil()
            }
        }
    }
}

/// How a loop was settled where hob could not see (People::SETTLED).
struct LoopSettling: Encodable {
    let how: String
    var note: String?
}

struct LoopDismissal: Encodable {
    let reason: String
    let neverAgain: Bool
}

/// Cards from the phone's contacts, for hob to make people of (People::Cards).
struct ContactImport: Encodable {
    /// hob's most in one request.
    static let limit = 100

    let cards: [Card]
    let realm: String

    struct Card: Encodable {
        let name: String
        let names: [String]
        let handles: [Handle]
        let keyDates: [KeyDate]
        /// Who the person says this is, once hob has asked: an id, or "new".
        var person: String?
    }

    struct Handle: Encodable {
        let address: String
        let kind: String
        var label: String?
    }

    struct KeyDate: Encodable {
        let kind: String
        /// YYYY-MM-DD, or --MM-DD without a year.
        let date: String
    }
}

struct ContactReceipt: Decodable {
    /// One for each card, in order.
    let results: [Result]

    struct Result: Decodable {
        let outcome: Outcome
        var person: PersonName?
        var reason: String?
        /// When unsure: who has the card's handles now.
        var people: [Holder]?
        var leftOut: [LeftOut]?
    }

    enum Outcome: String, Decodable { case created, updated, unchanged, unsure, refused }

    struct Holder: Decodable, Identifiable {
        let id: String
        let displayName: String
        let handles: [String]
    }

    struct LeftOut: Decodable {
        let address: String
        let reason: String
    }
}

// MARK: Records (RECORDS.md)

struct RecordsIndex: Decodable {
    let collections: [RecordCollection]
    let retracted: [RetractedRecord]
}

/// A named collection of what the agents keep. `schema`, `records` and
/// `retracted` only when read on its own.
struct RecordCollection: Decodable, Identifiable {
    let name: String
    let description: String
    let realm: String
    let owner: String
    var proposedBy: String?
    let key: String
    let schemaVersion: Int
    let hasSchema: Bool
    let count: Int
    var lastWriteAt: Date?
    var retractedAt: Date?
    var retractedBy: String?
    var schema: JSONValue?
    var records: [KeptRecord]?
    var retracted: [RetractedRecord]?

    var id: String { name }
}

struct KeptRecord: Decodable, Identifiable {
    let id: String
    let key: String
    let version: Int
    let data: JSONValue
    var links: [String]?
    let writtenBy: String
    var surface: String?
    let updatedAt: Date
}

/// Taken away, not gone: a person restores it or purges it for good.
struct RetractedRecord: Decodable, Identifiable {
    let id: String
    let ref: String
    let collection: String
    let retractedAt: Date
    var by: String?
    var reason: String?
}
