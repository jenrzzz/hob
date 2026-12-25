import Foundation

/// Where this phone was, and when (LOCATIONS.md).
struct LocationFix: Codable, Hashable {
    /// ISO 8601 with milliseconds: with the phone, what makes a fix itself.
    let at: String
    let latitude: Double
    let longitude: Double
    /// Metres: the true place is probably this near.
    let accuracy: Double
    var altitude: Double?
    var speed: Double?
    var course: Double?
    /// The phone has settled here, and says nothing more until it leaves.
    var still: Bool?
}

struct LocationReport: Encodable {
    /// hob's most in one report (Locations::BATCH_LIMIT).
    static let limit = 500

    let person: String
    let fixes: [LocationFix]
}

struct LocationReceipt: Decodable {
    let recorded: Int
}

struct LocationTrail: Decodable {
    /// Whose key this is.
    let person: String
    let fixes: [LocationFix]
    let truncated: Bool
    let kept: Kept

    struct Kept: Decodable {
        let count: Int
        var first: Date?
        var last: Date?
    }
}

struct LocationsDeleted: Decodable {
    let deleted: Int
}
