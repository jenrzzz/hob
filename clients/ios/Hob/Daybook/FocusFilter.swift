import AppIntents
import Foundation

/// Settings > Focus > a Focus > Add Filter > Hob: while that Focus is on,
/// agents cleared for `personal` are told the person is busy (DAYBOOK.md).
/// iOS says when it begins and ends, and never which Focus it is.
struct HobFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Tell Hob you're busy"
    static let description: IntentDescription? = "While this Focus is on, your household's agents know not to expect you."

    /// Nothing is what iOS gives when the Focus ends.
    @Parameter(title: "I am") var state: FocusState?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Tell Hob", subtitle: state.map { "\($0.words)" })
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults.standard
        if let state {
            guard DaybookSync.shared.settings.presence == true else { return .result() }
            let said = AvailabilityReport(observations: [.init(value: .init(state: state.rawValue), ttl: 12 * 3600)])
            try await Session.shared.reading { try await $0.say(said) }
            defaults.set(true, forKey: "focusSaid")
        } else if defaults.bool(forKey: "focusSaid") {
            // Only what a Focus said is a Focus's to take back.
            try await Session.shared.reading { try await $0.end(SituationEnding(kind: "availability")) }
            defaults.set(false, forKey: "focusSaid")
        }
        return .result()
    }
}

enum FocusState: String, AppEnum {
    case busy
    case doNotDisturb = "do_not_disturb"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Availability"
    static let caseDisplayRepresentations: [FocusState: DisplayRepresentation] = [.busy: "Busy", .doNotDisturb: "Not to be disturbed"]

    var words: String { self == .busy ? "Busy" : "Not to be disturbed" }
}
