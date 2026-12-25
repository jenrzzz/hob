import Foundation
import HealthKit

/// Reports the kinds of health data a person has turned on to hob, as their
/// own metrics (METRICS.md). HealthKit wakes the app when there is something
/// new; each time, the last couple of weeks are read and sent again, which
/// changes nothing on hob but the days that changed.
@MainActor
@Observable
final class HealthSync {
    static let shared = HealthSync()
    /// False where there is no Health at all, such as on a Mac.
    static let available = HKHealthStore.isHealthDataAvailable()

    enum Outcome: Equatable {
        case reported(Date)
        /// Health had nothing, or won't say that Hob may not read it.
        case nothing
        case failed(String)
    }

    private(set) var enabled: Set<HealthKind>
    private(set) var outcomes: [HealthKind: Outcome] = [:]
    /// Everything on hob under this key, as last read.
    private(set) var list: MetricList?
    private(set) var syncing = false

    /// Whose data this is. A key of someone else's stops the reporting.
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var reported: [String: Date]
    @ObservationIgnored private var observers: [HealthKind: HKObserverQuery] = [:]
    @ObservationIgnored private var pending: Set<HealthKind> = []
    @ObservationIgnored private var running: Task<Void, Never>?

    private static let defaults = UserDefaults.standard
    /// The first report, enough for a dozen weeks of trend.
    private static let firstDays = 90
    /// How far back each later one looks: a watch can be days late.
    private static let againDays = 14

    private init() {
        enabled = Set((Self.defaults.stringArray(forKey: "healthKinds") ?? []).compactMap(HealthKind.init))
        owner = Self.defaults.string(forKey: "healthOwner")
        reported = Self.defaults.dictionary(forKey: "healthReported") as? [String: Date] ?? [:]
    }

    /// At every launch, before it finishes: HealthKit may have launched the
    /// app only to tell these. Each observer also fires once on its own, so a
    /// launch is a sync.
    func start() {
        guard Self.available else { return }
        for kind in enabled { observe(kind) }
    }

    // MARK: Turning on and off

    /// The person's metric for a kind, if hob has one.
    func metric(for kind: HealthKind) -> Metric? {
        list.flatMap { list in list.metrics.first { $0.name == kind.metricName(for: list.principal) } }
    }

    func load() async throws {
        list = try await Session.shared.reading { try await $0.metrics() }
        if let list { checkOwner(list) }
    }

    /// Ask to read it, make its metric unless hob has one, and report.
    func enable(_ kind: HealthKind, defining definition: MetricDefinition? = nil) async throws {
        try await HealthReader.store.requestAuthorization(toShare: [], read: [kind.type])
        try await load()
        guard let list else { return }
        if let metric = metric(for: kind) {
            try check(metric, kind, for: list.principal)
            if metric.retiredAt != nil {
                _ = try await Session.shared.reading { try await $0.define(MetricDefinition(name: metric.name, retired: false)) }
            }
        } else if let definition {
            _ = try await Session.shared.reading { try await $0.define(definition) }
        } else {
            throw HobClient.Failure(status: 0, message: "hob is not counting this yet.")
        }
        owner = list.principal
        enabled.insert(kind)
        save()
        observe(kind)
        await sync([kind])
    }

    /// Stop reporting. What hob has, it keeps.
    func disable(_ kind: HealthKind) {
        if let query = observers.removeValue(forKey: kind) { HealthReader.store.stop(query) }
        HealthReader.store.disableBackgroundDelivery(for: kind.type) { _, _ in }
        enabled.remove(kind)
        outcomes[kind] = nil
        reported[kind.rawValue] = nil
        save()
    }

    /// The key is gone, or is someone else's.
    func stop() {
        enabled.forEach(disable)
        owner = nil
        list = nil
        save()
    }

    private func save() {
        Self.defaults.set(enabled.map(\.rawValue).sorted(), forKey: "healthKinds")
        Self.defaults.set(owner, forKey: "healthOwner")
        Self.defaults.set(reported, forKey: "healthReported")
    }

    private func observe(_ kind: HealthKind) {
        guard observers[kind] == nil else { return }
        let query = HKObserverQuery(sampleType: kind.type, predicate: nil) { _, done, error in
            guard error == nil else { return done() }
            Task { @MainActor in
                await HealthSync.shared.sync([kind])
                done()
            }
        }
        observers[kind] = query
        HealthReader.store.execute(query)
        HealthReader.store.enableBackgroundDelivery(for: kind.type, frequency: .hourly) { _, _ in }
    }

    // MARK: Reporting

    /// Report these kinds. One pass at a time: what is asked for during one
    /// is done before it ends.
    func sync(_ kinds: Set<HealthKind>? = nil) async {
        pending.formUnion(kinds ?? enabled)
        if running == nil {
            running = Task {
                syncing = true
                while !pending.isEmpty {
                    let kinds = pending.intersection(enabled)
                    pending = []
                    if !kinds.isEmpty { await pass(kinds) }
                }
                syncing = false
                running = nil
            }
        }
        await running?.value
    }

    private func pass(_ kinds: Set<HealthKind>) async {
        do {
            try await load()
        } catch {
            for kind in kinds { outcomes[kind] = .failed(error.localizedDescription) }
            return
        }
        for kind in HealthKind.allCases where kinds.contains(kind) && enabled.contains(kind) {
            do {
                outcomes[kind] = try await report(kind) ? .reported(Date()) : .nothing
            } catch let error as HKError where error.code == .errorDatabaseInaccessible {
                // The phone is locked and Health with it: next time.
            } catch {
                outcomes[kind] = .failed(error.localizedDescription)
            }
        }
        // For the numbers just reported.
        try? await load()
    }

    /// Whether there was anything to report.
    private func report(_ kind: HealthKind) async throws -> Bool {
        guard let list, let zone = TimeZone(identifier: list.timeZone) else {
            throw HobClient.Failure(status: 0, message: "hob did not say where the household is.")
        }
        guard let metric = metric(for: kind) else {
            throw HobClient.Failure(status: 0, message: "hob no longer counts this. Turn it off and on to start again.")
        }
        let unit = try check(metric, kind, for: list.principal)
        guard metric.retiredAt == nil else {
            throw HobClient.Failure(status: 0, message: "Retired on hob. Turn it off and on to count it again.")
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let started = Date()
        let today = calendar.startOfDay(for: started)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let last = reported[kind.rawValue]
        let first = last.map { min(day(-Self.againDays), calendar.startOfDay(for: $0)) } ?? day(-Self.firstDays)
        // Half a day's steps would drag an average down; in a total they only add.
        let end = kind.accumulates && metric.aggregate != "sum" ? today : day(1)

        let days = try await HealthReader.days(kind, in: unit, from: first, to: end, calendar: calendar)
        let points = days.map { MetricReport.Point(value: $0.value, at: $0.name, source: "Apple Health") }
        for start in stride(from: 0, to: points.count, by: MetricReport.limit) {
            // Turned off, or signed out, since this began.
            guard enabled.contains(kind), owner == list.principal else { return false }
            let batch = Array(points[start..<min(start + MetricReport.limit, points.count)])
            _ = try await Session.shared.reading { try await $0.report(MetricReport(metric: metric.name, points: batch)) }
        }
        // Nothing found may be nothing allowed: look as far back again once it is.
        guard !points.isEmpty else { return false }
        if enabled.contains(kind) {
            reported[kind.rawValue] = started
            save()
        }
        return true
    }

    /// That a metric is this person's and in a unit Health can give.
    @discardableResult
    private func check(_ metric: Metric, _ kind: HealthKind, for principal: String) throws -> HKUnit {
        guard metric.whose == principal else {
            throw HobClient.Failure(status: 0, message: "\(metric.name) on hob is \(metric.whose)'s, not yours.")
        }
        guard let unit = kind.units[metric.unit] else {
            throw HobClient.Failure(status: 0, message: "hob counts \(metric.name) in \(metric.unit), which Hob can't convert to.")
        }
        return unit
    }

    private func checkOwner(_ list: MetricList) {
        guard let owner, owner != list.principal else { return }
        stop()
        self.list = list
    }
}
