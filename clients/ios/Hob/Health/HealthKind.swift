import Foundation
import HealthKit

/// What Hob can read from Apple Health and report as a metric: one number a
/// day. Raw values are kept in defaults and end the metric's name on hob.
enum HealthKind: String, CaseIterable, Identifiable {
    case steps
    case activeEnergy = "active-energy"
    case exercise
    case sleep
    case weight
    case restingHeartRate = "resting-heart-rate"
    case heartRateVariability = "hrv"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: "Steps"
        case .activeEnergy: "Active energy"
        case .exercise: "Exercise"
        case .sleep: "Sleep"
        case .weight: "Weight"
        case .restingHeartRate: "Resting heart rate"
        case .heartRateVariability: "Heart rate variability"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .activeEnergy: "flame"
        case .exercise: "figure.run"
        case .sleep: "bed.double"
        case .weight: "scalemass"
        case .restingHeartRate: "heart"
        case .heartRateVariability: "waveform.path.ecg"
        }
    }

    var type: HKSampleType {
        switch self {
        case .steps: HKQuantityType(.stepCount)
        case .activeEnergy: HKQuantityType(.activeEnergyBurned)
        case .exercise: HKQuantityType(.appleExerciseTime)
        case .sleep: HKCategoryType(.sleepAnalysis)
        case .weight: HKQuantityType(.bodyMass)
        case .restingHeartRate: HKQuantityType(.restingHeartRate)
        case .heartRateVariability: HKQuantityType(.heartRateVariabilitySDNN)
        }
    }

    /// Adds up as the day goes on, so a day is not a day's worth until it ends.
    var accumulates: Bool {
        switch self {
        case .steps, .activeEnergy, .exercise: true
        case .sleep, .weight, .restingHeartRate, .heartRateVariability: false
        }
    }

    /// The units hob may be counting it in, by the name the metric gives them.
    var units: [String: HKUnit] {
        switch self {
        case .steps: ["steps": .count()]
        case .activeEnergy: ["kcal": .kilocalorie(), "kJ": .jouleUnit(with: .kilo)]
        case .exercise: ["minutes": .minute(), "hours": .hour()]
        case .sleep: ["hours": .hour(), "minutes": .minute()]
        case .weight: ["lb": .pound(), "kg": .gramUnit(with: .kilo)]
        case .restingHeartRate: ["bpm": .count().unitDivided(by: .minute())]
        case .heartRateVariability: ["ms": .secondUnit(with: .milli)]
        }
    }

    // MARK: A new metric

    private var defaultUnit: String {
        switch self {
        case .steps: "steps"
        case .activeEnergy: "kcal"
        case .exercise: "minutes"
        case .sleep: "hours"
        case .weight: Locale.current.measurementSystem == .us ? "lb" : "kg"
        case .restingHeartRate: "bpm"
        case .heartRateVariability: "ms"
        }
    }

    private var measure: String {
        switch self {
        case .steps: "The day's steps in Apple Health, phone and watch counted once"
        case .activeEnergy: "The day's active energy in Apple Health, without resting energy"
        case .exercise: "The day's exercise minutes in Apple Health"
        case .sleep: "Time asleep in Apple Health, from 18:00 the evening before to 18:00 on the day, without time in bed awake"
        case .weight: "The average of the day's weights in Apple Health"
        case .restingHeartRate: "The day's resting heart rate in Apple Health"
        case .heartRateVariability: "The average of the day's heart rate variability (SDNN) in Apple Health"
        }
    }

    /// What a period's number is: exercise adds up over the week, and the rest is a day's average.
    var periodWords: String { self == .exercise ? "a week's total" : "a week's daily average" }

    /// Named for its owner, since names are the whole household's.
    func metricName(for principal: String) -> String { "\(principal)-\(rawValue)" }

    func definition(for principal: String) -> MetricDefinition {
        MetricDefinition(
            name: metricName(for: principal), title: title, unit: defaultUnit, measure: measure + ". Reported by the Hob app.",
            aggregate: self == .exercise ? "sum" : "mean", period: "week",
            better: self == .restingHeartRate || self == .weight ? "lower" : "higher", realm: "personal"
        )
    }
}
