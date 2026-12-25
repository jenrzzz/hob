import Foundation

// MARK: People (PEOPLE.md)

struct PeopleList: Decodable {
    let people: [Row]
    let matched: Int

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
