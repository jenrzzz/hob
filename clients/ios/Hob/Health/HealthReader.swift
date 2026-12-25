import Foundation
import HealthKit

/// Apple Health, read a day at a time. Days are the calendar's it is given:
/// the household's, wherever the phone is, so a day keeps one number.
enum HealthReader {
    static let store = HKHealthStore()

    struct Day: Equatable {
        /// YYYY-MM-DD
        let name: String
        let value: Double
    }

    /// Each day's number from the day `first` begins up to `end`, oldest
    /// first. A day with nothing in Health is left out, never zero; Health
    /// does not say whether that is because Hob may not read it.
    static func days(_ kind: HealthKind, in unit: HKUnit, from first: Date, to end: Date, calendar: Calendar) async throws -> [Day] {
        let days: [Day]
        do {
            let first = try await firstWhole(kind, from: first, calendar: calendar)
            if let type = kind.type as? HKQuantityType {
                days = try await quantities(type, adding: kind.accumulates, in: unit, from: first, to: end, calendar: calendar)
            } else {
                days = try await sleep(in: unit, from: first, to: end, calendar: calendar)
            }
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
        return days.map { Day(name: $0.name, value: ($0.value * 100).rounded() / 100) }
    }

    /// Health's own statistics, which count the phone and the watch once. A
    /// query a day, since one over many days steps by the phone's clock: when
    /// that changes for summer and the household's doesn't, the days after
    /// would begin an hour out.
    private static func quantities(_ type: HKQuantityType, adding: Bool, in unit: HKUnit, from first: Date, to end: Date, calendar: Calendar) async throws -> [Day] {
        var days: [Day] = []
        var day = first
        while day < end, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            let collection = try await HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: day, end: next)),
                options: adding ? .cumulativeSum : .discreteAverage,
                anchorDate: day, intervalComponents: DateComponents(second: Int(next.timeIntervalSince(day)))
            ).result(for: store)
            let statistics = collection.statistics(for: day)
            if let quantity = adding ? statistics?.sumQuantity() : statistics?.averageQuantity() {
                days.append(Day(name: name(of: day, calendar), value: quantity.doubleValue(for: unit)))
            }
            day = next
        }
        return days
    }

    /// The first day Hob may read all of, from `first` on: a person can share
    /// only their recent data, which begins partway through a day.
    private static func firstWhole(_ kind: HealthKind, from first: Date, calendar: Calendar) async throws -> Date {
        guard #available(iOS 27.0, *), let earliest = try await store.earliestAuthorizedSampleDate(for: [kind.type])[kind.type] else { return first }
        // A night begins the evening before its day.
        let begins = kind == .sleep ? earliest.addingTimeInterval(6 * 3600) : earliest
        guard begins > first else { return first }
        let day = calendar.startOfDay(for: begins)
        return day == begins ? day : calendar.date(byAdding: .day, value: 1, to: day) ?? day
    }

    private static func sleep(in unit: HKUnit, from first: Date, to end: Date, calendar: Calendar) async throws -> [Day] {
        let evening = calendar.date(byAdding: .hour, value: -6, to: first) ?? first
        return nights(try await asleep(from: evening, to: end), from: first, to: end, calendar: calendar)
            .map { Day(name: $0.name, value: HKQuantity(unit: .second(), doubleValue: $0.value).doubleValue(for: unit)) }
    }

    /// Every stretch asleep, as each source saw it.
    static func asleep(from: Date, to end: Date) async throws -> [DateInterval] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: from, end: end),
            HKCategoryValueSleepAnalysis.predicateForSamples(equalTo: HKCategoryValueSleepAnalysis.allAsleepValues),
        ])
        let samples = try await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store)
        return samples.filter { $0.endDate > $0.startDate }.map { DateInterval(start: $0.startDate, end: $0.endDate) }
    }

    /// Those that overlap, or come within `apart` seconds, made one.
    static func stretches(_ intervals: [DateInterval], apart: TimeInterval = 0) -> [DateInterval] {
        intervals.sorted { $0.start < $1.start }.reduce(into: [DateInterval]()) { merged, next in
            if let last = merged.last, next.start.timeIntervalSince(last.end) <= apart {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, next.end))
            } else {
                merged.append(next)
            }
        }
    }

    /// Seconds asleep for each day, from 18:00 the evening before to 18:00.
    /// Time two sources both saw counts once.
    static func nights(_ asleep: [DateInterval], from first: Date, to end: Date, calendar: Calendar) -> [Day] {
        let stretches = stretches(asleep)
        var nights: [Day] = []
        var day = first
        while day < end, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            defer { day = next }
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day),
                  let from = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: yesterday),
                  let to = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) else { continue }
            let night = DateInterval(start: from, end: to)
            let seconds = stretches.compactMap { $0.intersection(with: night)?.duration }.reduce(0, +)
            if seconds > 0 { nights.append(Day(name: name(of: day, calendar), value: seconds)) }
        }
        return nights
    }

    private static func name(of date: Date, _ calendar: Calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
}
