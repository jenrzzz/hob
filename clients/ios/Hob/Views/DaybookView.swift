import MapKit
import SwiftUI

/// What agents may know of where a person is and has been, and the log
/// itself, a day at a time, to read and put right (DAYBOOK.md).
struct DaybookView: View {
    @Environment(Session.self) private var session
    @State private var sync = DaybookSync.shared
    @State private var tracker = LocationTracker.shared
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var daybook: Daybook?
    @State private var changing = false
    @State private var editing: DaybookEntry?
    @State private var deletingAll = false
    @State private var linking: DaybookAccount?
    @State private var account = ""
    @State private var adding = false
    @State private var hiding = false
    @State private var app = ""
    @State private var hidingSite = false
    @State private var site = ""
    @State private var removing: DaybookComputer?
    @State private var loadError: String?
    @State private var actionError: String?

    var body: some View {
        Form {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            sharing
            accounts
            computers
            browsing
            entries
            if daybook != nil {
                Section {
                    Button("Delete the whole log", role: .destructive) { deletingAll = true }
                        .confirmationDialog("Delete every day of your log?", isPresented: $deletingAll, titleVisibility: .visible) {
                            Button("Delete the log", role: .destructive) { deleteAll() }
                        } message: { Text("This can't be undone. Your trail, under Location, stays until you delete it there.") }
                }
            }
        }
        .navigationTitle("My day")
        .navigationBarTitleDisplayMode(.inline)
        .failure("Not done", $actionError)
        .alert("Link \(linking?.title ?? "")", isPresented: Binding(get: { linking != nil }, set: { if !$0 { linking = nil } }), presenting: linking) { service in
            TextField("Name or profile address", text: $account)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Link") { change(service.linking(account)) }
        } message: { Text($0.advice) }
        .refreshable {
            await tracker.send()
            await sync.sync(force: true)
            await load()
        }
        .task(id: day) {
            await load()
            await sync.sync()
        }
        .onChange(of: tracker.lastSent) { Task { await load() } }
        .sheet(isPresented: $adding, onDismiss: { Task { await load() } }) { AddComputerView() }
        .sheet(item: $editing, onDismiss: { Task { await load() } }) { DaybookEntryView(entry: $0) }
    }

    private var sharing: some View {
        Section {
            Toggle("Tell agents where I am now", isOn: setting(\.presence) { DaybookSettings(presence: $0) })
            Toggle("Keep a log of my days", isOn: setting(\.log) { DaybookSettings(log: $0) })
            if daybook != nil, !tracker.enabled, sync.settings.presence == true || sync.settings.log == true {
                NavigationLink(value: Route.location) {
                    Label("This phone isn't recording where you go", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            if sync.settings.presence == true, daybook?.homeKnown == false {
                Label("Tap a time at home below and mark it as home. Until then, no one is told home or away.", systemImage: "house").foregroundStyle(.orange)
            }
            if let error = sync.error { Text(error).font(.footnote).foregroundStyle(.red) }
        } footer: {
            Text("Now: the household is told only home or away. Agents cleared for personal are also told places you name, and whether you are driving or walking.\n\nThe log: only you, and agents you grant daybook.read. No one is given coordinates.\n\nTo say you're busy during a Focus: Settings, Focus, Add Filter, Hob.")
        }
        .disabled(changing || daybook == nil)
    }

    private func setting(_ path: KeyPath<DaybookSettings, Bool?>, _ change: @escaping (Bool) -> DaybookSettings) -> Binding<Bool> {
        Binding(get: { sync.settings[keyPath: path] == true }, set: { self.change(change($0)) })
    }

    private func change(_ settings: DaybookSettings) {
        changing = true
        Task {
            defer { changing = false }
            do {
                try await sync.set(settings)
                await load()
            } catch { actionError = error.localizedDescription }
        }
    }

    /// Music and games, which hob asks the services for itself.
    @ViewBuilder private var accounts: some View {
        if let settings = daybook?.settings {
            Section {
                ForEach(DaybookAccount.allCases) { service in
                    LabeledContent {
                        if let name = settings[keyPath: service.name] {
                            Menu(name) {
                                Button("Unlink \(service.title)", role: .destructive) { change(service.linking("")) }
                            }
                        } else if settings[keyPath: service.available] == true {
                            Button("Link") {
                                account = ""
                                linking = service
                            }
                            .accessibilityLabel("Link \(service.title)")
                        } else {
                            Text("hob has no key")
                        }
                    } label: { Label(service.title, systemImage: service.symbol) }
                }
            } header: { Text("Music and games") } footer: {
                Text("What you listen to and play joins your log, and what agents cleared for personal are told of now, whichever of the two is on above.")
            }
            .disabled(changing)
        }
    }

    /// Which app is in front on their own computers (clients/desk).
    @ViewBuilder private var computers: some View {
        if let daybook {
            let hidden = daybook.settings.hiddenApps ?? []
            Section {
                ForEach(daybook.computers) { computer in
                    LabeledContent {
                        Menu(computer.lastSeenAt.map { $0.formatted(.relative(presentation: .named)) } ?? "not yet") {
                            Button("Remove \(computer.name)", role: .destructive) { removing = computer }
                        }
                        .accessibilityLabel("\(computer.name), last heard from")
                    } label: { Label(computer.name, systemImage: computer.platform == "windows" ? "pc" : "desktopcomputer") }
                }
                Button("Add a computer") { adding = true }
                if !daybook.computers.isEmpty || !hidden.isEmpty {
                    ForEach(hidden, id: \.self) { name in
                        LabeledContent {
                            Button("Allow") { change(DaybookSettings(hiddenApps: hidden.filter { $0 != name })) }.accessibilityLabel("Allow \(name)")
                        } label: { Label(name, systemImage: "eye.slash") }
                    }
                    Button("Never record an app") {
                        app = ""
                        hiding = true
                    }
                }
            } header: { Text("Computers") } footer: {
                Text("The name of the app in front, and whether you are there. Never what is in a window, and never Brave. Add only computers that are yours, not your employer's.")
            }
            .disabled(changing)
            .alert("Never record an app", isPresented: $hiding) {
                TextField("Its name", text: $app).autocorrectionDisabled()
                Button("Cancel", role: .cancel) {}
                Button("Never record") { change(DaybookSettings(hiddenApps: hidden + [app])) }
                    .disabled(app.trimmingCharacters(in: .whitespaces).isEmpty)
            } message: { Text("As your log names it. What is already in the log goes too.") }
            .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { computer in
                Button("Remove", role: .destructive) { remove(computer) }
            } message: { _ in Text("It stops reporting. What it reported stays in your log.") }
        }
    }

    /// The sites Firefox and Safari have been to, for no one but them.
    @ViewBuilder private var browsing: some View {
        if let daybook, !daybook.computers.isEmpty || daybook.settings.browsing == true {
            let on = daybook.settings.browsing == true
            let hidden = daybook.settings.hiddenSites ?? []
            Section {
                Toggle("Keep the sites I visit", isOn: setting(\.browsing) { DaybookSettings(browsing: $0) })
                if on {
                    if daybook.settings.log != true {
                        Label("Nothing is kept until you keep a log of your days, above.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    ForEach(daybook.computers) { computer in
                        LabeledContent(computer.platform == "windows" ? "Firefox on \(computer.name)" : "Safari on \(computer.name)",
                                       value: computer.browsedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "not yet")
                    }
                    if daybook.computers.contains(where: { $0.platform == "macos" && $0.browsedAt == nil }) {
                        ShareLink("Set up Safari on a Mac", item: "curl -fsS \(Config.serverURL)/desk/install.sh | sh -s browsing")
                    }
                }
                ForEach(hidden, id: \.self) { name in
                    LabeledContent {
                        Button("Allow") { change(DaybookSettings(hiddenSites: hidden.filter { $0 != name })) }.accessibilityLabel("Allow \(name)")
                    } label: { Label(name, systemImage: "eye.slash") }
                }
                if on || !hidden.isEmpty {
                    Button("Never keep a site") {
                        site = ""
                        hidingSite = true
                    }
                }
            } header: { Text("Browsing") } footer: {
                Text("Only the site, like example.com, and when. Never the page, a title or a search, and nothing from private windows. Only you can see it: no agent can.\n\nSafari on one Mac covers your iPhone too, if Safari is on in iCloud. The line above to set it up is for Terminal there.")
            }
            .disabled(changing)
            .alert("Never keep a site", isPresented: $hidingSite) {
                TextField("example.com", text: $site)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Cancel", role: .cancel) {}
                Button("Never keep it") { change(DaybookSettings(hiddenSites: hidden + [site])) }
                    .disabled(site.trimmingCharacters(in: .whitespaces).isEmpty)
            } message: { Text("With every site under it. What is already in the log goes too.") }
        }
    }

    private func remove(_ computer: DaybookComputer) {
        changing = true
        Task {
            defer { changing = false }
            do {
                _ = try await session.reading { try await $0.remove(computer: computer.id) }
                await load()
            } catch { actionError = error.localizedDescription }
        }
    }

    private var entries: some View {
        Section {
            DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date)
            if let daybook {
                if daybook.entries.isEmpty { Text("Nothing logged").foregroundStyle(.secondary) }
                ForEach(daybook.entries) { entry in
                    Button { editing = entry } label: { DaybookRow(entry: entry) }.buttonStyle(.plain)
                }
            } else if loadError == nil {
                ProgressView()
            }
        } footer: {
            if daybook?.entries.isEmpty == false { Text("Tap one to name its place or put it right.") }
        }
    }

    private func load() async {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        do {
            let fresh = try await session.reading { try await $0.daybook(from: start, to: end) }
            guard !Task.isCancelled else { return }
            daybook = fresh
            sync.adopt(fresh)
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func deleteAll() {
        Task {
            do {
                _ = try await session.withPasskey { try await $0.deleteDaybook() }
                await load()
            } catch is CancellationError {
            } catch { actionError = error.localizedDescription }
        }
    }
}

private enum DaybookAccount: String, CaseIterable, Identifiable {
    case lastfm, steam

    var id: Self { self }
    var title: String { self == .lastfm ? "Last.fm" : "Steam" }
    var symbol: String { self == .lastfm ? "music.note" : "gamecontroller" }
    var name: KeyPath<DaybookSettings, String?> { self == .lastfm ? \.lastfm : \.steam }
    var available: KeyPath<DaybookSettings, Bool?> { self == .lastfm ? \.lastfmAvailable : \.steamAvailable }
    var advice: String {
        self == .lastfm
            ? "The last two weeks come first. Recent listening must not be hidden in Last.fm's privacy settings."
            : "Your profile and its game details must be public in Steam's privacy settings."
    }

    func linking(_ account: String) -> DaybookSettings {
        self == .lastfm ? DaybookSettings(lastfm: account) : DaybookSettings(steam: account)
    }
}

/// A code, and the one line to run on the computer it is for.
private struct AddComputerView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var windows = false
    @State private var code: ComputerCode?
    @State private var error: String?

    private var command: String {
        let base = "\(Config.serverURL)/desk/install"
        return windows ? "irm \(base).ps1 | iex" : "curl -fsS \(base).sh | sh"
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Computer", selection: $windows) {
                    Text("Mac").tag(false)
                    Text("Windows").tag(true)
                }
                .pickerStyle(.segmented)
                Section {
                    Text(command).font(.callout.monospaced()).textSelection(.enabled)
                    ShareLink("Send to the computer", item: command)
                } header: { Text(windows ? "In PowerShell, run" : "In Terminal, run") }
                Section {
                    if let code {
                        Text(code.code).font(.largeTitle.monospaced().bold()).frame(maxWidth: .infinity).textSelection(.enabled)
                    } else if let error {
                        Text(error).foregroundStyle(.red)
                        Button("Try again") { Task { await ask() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } header: { Text("And give it this code") } footer: {
                    if let code { Text("Good once, until \(code.expiresAt.formatted(date: .omitted, time: .shortened)).") }
                }
            }
            .navigationTitle("Add a computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await ask() }
        }
    }

    private func ask() async {
        guard code == nil else { return }
        error = nil
        do { code = try await session.reading { try await $0.computerCode() } } catch { self.error = error.localizedDescription }
    }
}

private struct DaybookRow: View {
    let entry: DaybookEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: entry.symbol).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(entry.words)
                    if entry.at?.private == true { Image(systemName: "eye.slash").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Private") }
                }
                Text(entry.times).font(.footnote).foregroundStyle(.secondary)
                if let songs = entry.details { Text(songs.formatted(.list(type: .and, width: .narrow))).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension DaybookEntry {
    var words: String {
        switch kind {
        case "stay": return at?.name ?? (at?.home == true ? "Home" : place ?? "Somewhere unnamed")
        case "gap": return "Nothing known"
        default:
            let how = (activity ?? kind).prefix(1).uppercased() + (activity ?? kind).dropFirst()
            guard let distanceM, distanceM >= 100 else { return how }
            return how + ", " + Measurement(value: distanceM, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        }
    }

    var times: String {
        let clock = Date.FormatStyle(date: .omitted, time: .shortened)
        let length = Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
        return "\(from.formatted(clock)) – \(to?.formatted(clock) ?? "now") · \(length)\(corrected == true ? " · corrected" : "")"
    }

    var symbol: String {
        switch (kind, activity) {
        case ("stay", _): return at?.home == true ? "house" : "mappin.and.ellipse"
        case ("gap", _): return "questionmark"
        case ("sleep", _): return "bed.double"
        case ("music", _): return "music.note"
        case ("game", _): return "gamecontroller"
        case ("computer", _): return "desktopcomputer"
        case ("browsing", _): return "globe"
        case (_, "driving"): return "car"
        case (_, "cycling"): return "bicycle"
        case (_, "walking"), (_, "hiking"): return "figure.walk"
        case (_, "running"): return "figure.run"
        case ("workout", _): return "figure.mixed.cardio"
        default: return "arrow.triangle.turn.up.right.diamond"
        }
    }
}

/// One line of the log: its place, its own words and times, or gone.
private struct DaybookEntryView: View {
    let entry: DaybookEntry

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var home: Bool
    @State private var hidden: Bool
    @State private var radius: Double
    @State private var words: String
    @State private var from: Date
    @State private var to: Date
    @State private var hiding: String?
    @State private var working = false
    @State private var error: String?

    init(entry: DaybookEntry) {
        self.entry = entry
        _name = State(initialValue: entry.at?.name ?? "")
        _home = State(initialValue: entry.at?.home ?? false)
        _hidden = State(initialValue: entry.at?.private ?? false)
        _radius = State(initialValue: entry.at?.radius ?? 100)
        _words = State(initialValue: Self.words(entry))
        _from = State(initialValue: entry.from)
        _to = State(initialValue: entry.to ?? Date())
    }

    private static func words(_ entry: DaybookEntry) -> String { (entry.kind == "stay" ? entry.place : entry.activity) ?? "" }

    private var trimmed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var placeChanged: Bool {
        guard let at = entry.at else { return false }
        return name.trimmingCharacters(in: .whitespacesAndNewlines) != (at.name ?? "") || home != at.home || hidden != at.private || radius != at.radius
    }
    private var correction: DaybookCorrection.Fields? {
        guard let ended = entry.to else { return nil }
        var fields = DaybookCorrection.Fields()
        var changed = false
        if !trimmed.isEmpty, trimmed != Self.words(entry) {
            if entry.kind == "stay" { fields.label = trimmed } else { fields.activity = trimmed }
            changed = true
        }
        if from != entry.from { fields.from = DaybookSync.stamp(from); changed = true }
        if to != ended { fields.to = DaybookSync.stamp(to); changed = true }
        return changed ? fields : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if let at = entry.at { place(at) }
                if let details = entry.details {
                    switch entry.kind {
                    case "computer": apps(details)
                    case "browsing": sites(details)
                    default: Section("Songs") { ForEach(details, id: \.self) { Text($0) } }
                    }
                }
                if entry.to != nil {
                    Section {
                        if entry.kind != "gap" {
                            TextField(entry.kind == "stay" ? "Where" : "What", text: $words)
                        }
                        DatePicker("From", selection: $from, in: ...to)
                        DatePicker("To", selection: $to, in: from...Date())
                    } header: { Text("Only this time") } footer: { Text("What you change here stays as you put it.") }
                    Section {
                        Button("Remove from the log", role: .destructive) { run { _ = try await $0.remove(entry: entry.id) } }
                    } footer: { Text("This time stays blank.") }
                } else {
                    Section {} footer: { Text("Still going on. Its times can be changed once it has ended.") }
                }
            }
            .disabled(working)
            .navigationTitle(entry.words)
            .navigationBarTitleDisplayMode(.inline)
            .failure("Not changed", $error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if working { ProgressView() } else { Button("Save", action: save).disabled(!placeChanged && correction == nil) }
                }
            }
        }
    }

    private func apps(_ details: [String]) -> some View {
        Section {
            ForEach(details, id: \.self) { detail in
                let name = detail.replacing(/\s\d+ min$/, with: "")
                Button { hiding = name } label: { Text(detail).foregroundStyle(.primary) }
            }
        } header: { Text("Apps") } footer: { Text("Tap one never to have it recorded.") }
        .confirmationDialog("Never record \(hiding ?? "")?", isPresented: Binding(get: { hiding != nil }, set: { if !$0 { hiding = nil } }),
                            titleVisibility: .visible, presenting: hiding) { name in
            Button("Never record it", role: .destructive) {
                let hidden = (DaybookSync.shared.settings.hiddenApps ?? []) + [name]
                run { _ = try await $0.set(DaybookSettings(hiddenApps: hidden)) }
            }
        } message: { _ in Text("It goes from the rest of your log too, on every computer.") }
    }

    private func sites(_ details: [String]) -> some View {
        Section {
            ForEach(details, id: \.self) { site in
                Button { hiding = site } label: { Text(site).foregroundStyle(.primary) }
            }
        } header: { Text("Sites") } footer: { Text("Tap one never to have it kept.") }
        .confirmationDialog("Never keep \(hiding ?? "")?", isPresented: Binding(get: { hiding != nil }, set: { if !$0 { hiding = nil } }),
                            titleVisibility: .visible, presenting: hiding) { site in
            Button("Never keep it", role: .destructive) {
                let hidden = (DaybookSync.shared.settings.hiddenSites ?? []) + [site]
                run { _ = try await $0.set(DaybookSettings(hiddenSites: hidden)) }
            }
        } message: { _ in Text("It goes from the rest of your log too, with every site under it.") }
    }

    private func place(_ at: DaybookPlace) -> some View {
        let middle = CLLocationCoordinate2D(latitude: at.latitude, longitude: at.longitude)
        return Section {
            Map(initialPosition: .region(MKCoordinateRegion(center: middle, latitudinalMeters: 600, longitudinalMeters: 600)), interactionModes: []) {
                MapCircle(center: middle, radius: radius).foregroundStyle(.blue.opacity(0.2)).stroke(.blue, lineWidth: 2)
            }
            .frame(height: 180)
            .allowsHitTesting(false)
            .listRowInsets(EdgeInsets())
            TextField("Name this place", text: $name)
            Toggle("This is home", isOn: $home)
            Toggle("Private", isOn: $hidden)
            Stepper("Within \(Int(radius)) m", value: $radius, in: 50...500, step: 25)
        } header: { Text("Place") } footer: {
            Text(hidden ? "Everyone but you is told only that you were away." : "Used for every time you are here. Agents you let know where you are, or read your log, see the name.")
        }
    }

    private func save() {
        let change = placeChanged ? DaybookPlaceChange(place: .init(name: name, home: home, private: hidden, radius: radius)) : nil
        let correction = correction
        run {
            if let change, let at = entry.at { _ = try await $0.change(place: at.id, change) }
            if let correction { try await $0.correct(entry: entry.id, DaybookCorrection(entry: correction)) }
        }
    }

    private func run(_ work: @escaping (HobClient) async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do {
                try await session.reading(work)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
