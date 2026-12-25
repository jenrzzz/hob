import CoreMotion
import Foundation
import HealthKit

/// Tells hob how this phone's person moves, exercises and sleeps, for their
/// daybook (DAYBOOK.md). Where they go is LocationTracker's; hob puts the two
/// together. Nothing is read or sent until the log or presence is on.
@MainActor
@Observable
final class DaybookSync {
    static let shared = DaybookSync()

    private(set) var settings: DaybookSettings
    private(set) var error: String?

    /// Whose day this is. Another person's key does not get it.
    @ObservationIgnored private(set) var owner: String?
    @ObservationIgnored private let motion = CMMotionActivityManager()
    @ObservationIgnored private var observers: [HKObserverQuery] = []
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var lastSync = Date.distantPast
    /// The last report of each stretch, so that the same one is not sent again.
    @ObservationIgnored private var sent: [String: [DaybookReport.Span]] = [:]

    private static let defaults = UserDefaults.standard
    private static let every: TimeInterval = 5 * 60
    /// All that the phone remembers of its motion.
    private static let motionDays = 7
    private static let healthDays = 14
    private static let healthTypes: [HKSampleType] = [.workoutType(), HKCategoryType(.sleepAnalysis)]
    private static let distances: [HKQuantityType] = [
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling), HKQuantityType(.distanceSwimming),
    ]

    private init() {
        settings = DaybookSettings(presence: Self.defaults.bool(forKey: "daybookPresence"), log: Self.defaults.bool(forKey: "daybookLog"))
        owner = Self.defaults.string(forKey: "daybookOwner")
    }

    private var on: Bool { settings.log == true || settings.presence == true }

    /// At every launch, before it finishes: HealthKit may have launched the
    /// app only to say there is a new workout.
    func start() {
        guard settings.log == true, HealthSync.available, observers.isEmpty else { return }
        for type in Self.healthTypes {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, done, error in
                guard error == nil else { return done() }
                Task { @MainActor in
                    await DaybookSync.shared.sync(force: true)
                    done()
                }
            }
            observers.append(query)
            HealthReader.store.execute(query)
            HealthReader.store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
        }
    }

    /// What hob says is on, for whoever this key is.
    func adopt(_ daybook: Daybook) {
        if let owner, owner != daybook.person { stop() }
        owner = daybook.person
        settings = daybook.settings
        save()
        if settings.log == true { start() } else { unobserve() }
    }

    /// Change what is on. iOS is asked for leave first, and what is refused is
    /// just left out of the day.
    func set(_ change: DaybookSettings) async throws {
        if change.log == true, HealthSync.available {
            try? await HealthReader.store.requestAuthorization(toShare: [], read: Set(Self.healthTypes + Self.distances))
        }
        settings = try await Session.shared.reading { try await $0.set(change) }
        save()
        if settings.log == true { start() } else { unobserve() }
        await sync(force: true)
    }

    /// The key is gone, or is someone else's.
    func stop() {
        unobserve()
        settings = DaybookSettings(presence: false, log: false)
        owner = nil
        error = nil
        sent = [:]
        save()
    }

    private func unobserve() {
        observers.forEach(HealthReader.store.stop)
        observers = []
    }

    private func save() {
        Self.defaults.set(settings.presence == true, forKey: "daybookPresence")
        Self.defaults.set(settings.log == true, forKey: "daybookLog")
        Self.defaults.set(owner, forKey: "daybookOwner")
    }

    // MARK: Reporting

    /// Every few minutes at most, unless something asks for it now.
    func sync(force: Bool = false) async {
        guard on, let owner, force || Date().timeIntervalSince(lastSync) >= Self.every else { return }
        if running == nil {
            lastSync = Date()
            running = Task {
                do {
                    try await reportMotion(for: owner)
                    if settings.log == true, HealthSync.available { try await reportHealth(for: owner) }
                    error = nil
                } catch let failure as HKError where failure.code == .errorDatabaseInaccessible {
                    // The phone is locked and Health with it: next time.
                } catch {
                    self.error = error.localizedDescription
                }
                running = nil
            }
        }
        await running?.value
    }

    /// A day at a time, by the phone's clock. Older days are settled, so after
    /// the first pass only today and yesterday are asked for.
    private func reportMotion(for owner: String) async throws {
        guard CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() != .denied,
              CMMotionActivityManager.authorizationStatus() != .restricted else { return }
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let first = settings.log == true && sent.isEmpty ? Self.motionDays - 1 : 1
        for back in stride(from: first, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today), let next = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let end = min(next, now)
            guard end > day else { continue }
            let activities = try await motion(from: day, to: end)
            try await send("motion", Self.spans(of: activities, from: day, to: end), from: day, to: next, now: now, for: owner)
        }
    }

    private func motion(from: Date, to: Date) async throws -> [CMMotionActivity] {
        try await withCheckedThrowingContinuation { done in
            motion.queryActivityStarting(from: from, to: to, to: .main) { activities, error in
                if let error { done.resume(throwing: error) } else { done.resume(returning: activities ?? []) }
            }
        }
    }

    /// Stretches of a minute or more of one way of moving. Each activity lasts
    /// until the next; a stop of two minutes, as at lights, does not end one.
    static func spans(of activities: [CMMotionActivity], from: Date, to: Date) -> [DaybookReport.Span] {
        var stretches: [(how: String, from: Date, to: Date)] = []
        for (index, activity) in activities.enumerated() {
            guard activity.confidence != .low, let how = how(activity) else { continue }
            let start = max(activity.startDate, from)
            let end = min(index + 1 < activities.count ? activities[index + 1].startDate : to, to)
            guard end > start else { continue }
            if let last = stretches.last, last.how == how, start.timeIntervalSince(last.to) < 120 {
                stretches[stretches.count - 1].to = end
            } else {
                stretches.append((how, start, end))
            }
        }
        return stretches.filter { $0.to.timeIntervalSince($0.from) >= 60 }
            .map { DaybookReport.Span(activity: $0.how, from: stamp($0.from), to: stamp($0.to)) }
    }

    private static func how(_ activity: CMMotionActivity) -> String? {
        if activity.automotive { return "driving" }
        if activity.cycling { return "cycling" }
        if activity.running { return "running" }
        return activity.walking ? "walking" : nil
    }

    private func reportHealth(for owner: String) async throws {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        guard let first = Calendar.current.date(byAdding: .day, value: -Self.healthDays, to: today) else { return }
        // Those that began since: one that began before is not in the stretch.
        let since = HKQuery.predicateForSamples(withStart: first, end: now, options: .strictStartDate)

        let workouts = try await HKSampleQueryDescriptor(predicates: [.workout(since)], sortDescriptors: [SortDescriptor(\.startDate)])
            .result(for: HealthReader.store)
            .filter { $0.endDate > $0.startDate && $0.endDate <= now }
            .map { workout in
                DaybookReport.Span(
                    activity: workout.workoutActivityType.words, from: Self.stamp(workout.startDate), to: Self.stamp(workout.endDate),
                    distance: Self.distances.lazy.compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }.first { $0 > 0 })
            }
        try await send("workout", workouts, from: first, to: now, now: now, for: owner)

        let asleep = try await HealthReader.asleep(from: first, to: now)
        // Up for less than an hour is the same night.
        let nights = HealthReader.stretches(asleep, apart: 3600).filter { $0.start >= first && $0.end <= now }
        try await send("sleep", nights.map { DaybookReport.Span(activity: "asleep", from: Self.stamp($0.start), to: Self.stamp($0.end)) },
                       from: first, to: now, now: now, for: owner)
    }

    private func send(_ kind: String, _ spans: [DaybookReport.Span], from: Date, to: Date, now: Date, for owner: String) async throws {
        let key = "\(kind) \(Self.stamp(from))"
        guard sent[key] != spans else { return }
        guard self.owner == owner, on, spans.count <= DaybookReport.limit else { return }
        let report = DaybookReport(person: owner, kind: kind, from: Self.stamp(from), to: Self.stamp(max(to, now)), spans: spans)
        _ = try await Session.shared.reading { try await $0.report(report) }
        sent[key] = spans
    }

    static func stamp(_ date: Date) -> String { clock.string(from: date) }

    private static let clock: ISO8601DateFormatter = {
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return clock
    }()
}

private extension HKWorkoutActivityType {
    var words: String {
        switch self {
        case .running: "running"
        case .walking: "walking"
        case .hiking: "hiking"
        case .cycling: "cycling"
        case .swimming: "swimming"
        case .rowing: "rowing"
        case .yoga: "yoga"
        case .pilates: "pilates"
        case .elliptical: "elliptical"
        case .stairClimbing, .stairs, .stepTraining: "climbing stairs"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "strength training"
        case .coreTraining: "core training"
        case .highIntensityIntervalTraining: "interval training"
        case .climbing: "climbing"
        case .tennis: "tennis"
        case .basketball: "basketball"
        case .soccer: "soccer"
        case .golf: "golf"
        case .downhillSkiing, .crossCountrySkiing: "skiing"
        case .snowboarding: "snowboarding"
        case .socialDance, .cardioDance: "dancing"
        default: "workout"
        }
    }
}
