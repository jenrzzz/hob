import Foundation

/// What the household counts, as this key sees it (V1::MetricsController).
struct MetricList: Decodable {
    /// Whose key this is.
    let principal: String
    /// Where the household is: its days are a metric's days.
    let timeZone: String
    /// What a metric may be counted in, lowest first.
    let realms: [String]
    let metrics: [Metric]
}

struct Metric: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let title: String
    let unit: String
    let aggregate: String
    let period: String
    let better: String
    var target: Double?
    let whose: String
    var retiredAt: Date?
    let realm: String
    var latest: Reading?

    struct Reading: Decodable, Hashable {
        let at: Date
        let value: Double
    }
}

/// A new metric, or a change to one: only what is set is sent.
struct MetricDefinition: Encodable {
    var name: String
    var title: String?
    var unit: String?
    var measure: String?
    var aggregate: String?
    var period: String?
    var better: String?
    var target: Double?
    var tolerance: Double?
    var realm: String?
    var retired: Bool?
}

struct MetricDefined: Decodable {
    let metric: Metric
}

struct MetricReport: Encodable {
    /// hob's most in one report (Metrics::BATCH_LIMIT).
    static let limit = 100

    let metric: String
    let points: [Point]

    struct Point: Encodable {
        let value: Double
        /// A day (YYYY-MM-DD), so reporting it again corrects it.
        let at: String
        let source: String
    }
}

/// One number, as it happens (a shortcut): with no `at` hob times it now, so
/// each is a point of its own and a summed metric adds them up.
struct MetricReading: Encodable {
    let metric: String
    let points: [Point]

    struct Point: Encodable {
        let value: Double
        var note: String?
        let source: String
    }
}

struct MetricReceipt: Decodable {
    let changed: Int
}
