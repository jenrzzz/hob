import SwiftUI

/// Which of a person's Apple Health numbers this phone reports to hob.
struct HealthView: View {
    @State private var health = HealthSync.shared
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var working: HealthKind?
    @State private var defining: HealthKind?

    var body: some View {
        Form {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            Section {
                ForEach(HealthKind.allCases) { kind in row(kind) }
            } footer: {
                Text("Each one you turn on is sent to hob as a metric of yours, one number a day, starting with the last three months. Nothing else leaves Health, and Hob never writes to it. Turning one off stops the reports; hob keeps what it has.")
            }
            if !health.enabled.isEmpty {
                Section {
                    Button {
                        Task { await health.sync() }
                    } label: {
                        HStack {
                            Text("Report now")
                            Spacer()
                            if health.syncing { ProgressView() }
                        }
                    }
                    .disabled(health.syncing)
                } footer: {
                    Text(UIApplication.shared.backgroundRefreshStatus == .available
                        ? "New numbers also go on their own, when iOS gives Hob a moment. A daily average, such as steps, waits for the day to end."
                        : "New numbers go when you open Hob. To send them without it, turn on Background App Refresh for Hob in iOS Settings.")
                }
            }
        }
        .navigationTitle("Health")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .failure("Not turned on", $actionError)
        .sheet(item: $defining) { kind in
            if let list = health.list {
                NewHealthMetricView(kind: kind, principal: list.principal, realms: list.realms)
            }
        }
    }

    private func row(_ kind: HealthKind) -> some View {
        Toggle(isOn: Binding(get: { health.enabled.contains(kind) || working == kind }, set: { turn(kind, on: $0) })) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title)
                    if health.enabled.contains(kind) { status(kind).font(.caption).foregroundStyle(.secondary) }
                }
            } icon: {
                Image(systemName: kind.symbol)
            }
        }
        .disabled(health.list == nil && !health.enabled.contains(kind) || working != nil)
    }

    @ViewBuilder
    private func status(_ kind: HealthKind) -> some View {
        switch health.outcomes[kind] {
        case .failed(let message):
            Text(message).foregroundStyle(.red)
        case .nothing:
            Text("Nothing in Health to report. If there should be, allow Hob under Sharing in the Health app.")
        default:
            if let metric = health.metric(for: kind), let latest = metric.latest, let zone = health.list.flatMap({ TimeZone(identifier: $0.timeZone) }) {
                Text("\(latest.value.formatted(.number.precision(.fractionLength(0...1)))) \(metric.unit) on \(latest.at.formatted(Self.day(zone)))")
            } else {
                Text("Not reported yet")
            }
        }
    }

    /// The household's day, which is midnight there.
    private static func day(_ zone: TimeZone) -> Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday().month().day()
        style.timeZone = zone
        return style
    }

    private func turn(_ kind: HealthKind, on: Bool) {
        guard on else { return health.disable(kind) }
        guard health.metric(for: kind) != nil else {
            defining = kind
            return
        }
        working = kind
        Task {
            defer { working = nil }
            do { try await health.enable(kind) } catch { actionError = error.localizedDescription }
        }
    }

    private func load() async {
        do {
            try await health.load()
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// What hob asks of a new metric that only its person knows: which way it
/// should go, to what, and who may see it.
private struct NewHealthMetricView: View {
    let kind: HealthKind
    let realms: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var definition: MetricDefinition
    @State private var better: String
    @State private var realm: String
    @State private var target: Double?
    @State private var tolerance: Double?
    @State private var saving = false
    @State private var error: String?

    init(kind: HealthKind, principal: String, realms: [String]) {
        self.kind = kind
        self.realms = realms
        let definition = kind.definition(for: principal)
        _definition = State(initialValue: definition)
        _better = State(initialValue: definition.better ?? "higher")
        _realm = State(initialValue: realms.contains("personal") ? "personal" : realms.last ?? "household")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Better", selection: $better) {
                        Text("Higher").tag("higher")
                        Text("Lower").tag("lower")
                        Text("Near a target").tag("near")
                    }
                    number("Target", $target, prompt: better == "near" ? "Required" : "None")
                    if better == "near" { number("Give or take", $tolerance, prompt: "0") }
                } footer: {
                    Text("hob holds \(kind.periodWords) to the target. Your assistant can change these later.")
                }
                Section {
                    Picker("Realm", selection: $realm) {
                        ForEach(realms, id: \.self) { Text(JSONValue.label($0)).tag($0) }
                    }
                } footer: {
                    Text("Anyone, and any agent, cleared for this realm can read it. This can't be changed later.")
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Report") { Task { await save() } }.disabled(better == "near" && target == nil)
                    }
                }
            }
        }
    }

    private func number(_ label: String, _ value: Binding<Double?>, prompt: String) -> some View {
        LabeledContent(label) {
            HStack {
                TextField(label, value: value, format: .number, prompt: Text(prompt))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                Text(definition.unit ?? "").foregroundStyle(.secondary)
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        definition.better = better
        definition.target = target
        definition.tolerance = better == "near" ? tolerance : nil
        definition.realm = realm
        do {
            try await HealthSync.shared.enable(kind, defining: definition)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
