import SwiftUI

/// The household's e-ink displays: what each is showing, and the way to its
/// rotation, its posts, and the boards there are to show.
struct DisplaysView: View {
    @Environment(Session.self) private var session
    @State private var displays: [HouseDisplay] = []
    @State private var loaded = false
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            ForEach(displays) { display in
                NavigationLink(value: Route.display(display.id)) { row(display) }
            }
            if loaded {
                Section {
                    NavigationLink(value: Route.displayBoards) { Label("Boards", systemImage: "square.grid.2x2") }
                } footer: {
                    Text("What there is to show. A board goes only on screens at or above its realm.")
                }
            }
        }
        .overlay {
            if displays.isEmpty && loadError == nil {
                if loaded { ContentUnavailableView("No displays", systemImage: "rectangle.on.rectangle") } else { ProgressView() }
            }
        }
        .navigationTitle("Displays")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ display: HouseDisplay) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let showing = display.showing {
                DisplayFrame(display: display.id, aspect: display.aspect, version: showing.frame ?? showing.source)
                    .frame(width: 96)
                    .accessibilityLabel("What \(display.name) shows")
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(display.name).font(.headline)
                    Spacer()
                    Text(display.realm).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                if let showing = display.showing {
                    Text("\(showing.title) · \(span(showing.remaining)) more").font(.subheadline)
                } else if display.open == false {
                    Text("Above this key's clearance").font(.subheadline).foregroundStyle(.secondary)
                }
                Text(([display.model] + display.roles + (display.status == "active" ? [] : [display.status])).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        do {
            displays = try await session.displays()
            loadError = nil
            loaded = true
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// A screen's picture: what it shows now, or one of its boards as it would
/// draw it. Always black on white, whatever the phone's theme: it is a
/// picture of paper. `version` changing draws it again.
struct DisplayFrame: View {
    let display: String
    var board: String?
    let aspect: CGFloat
    var version: String = ""

    @Environment(Session.self) private var session
    @State private var image: UIImage?
    @State private var error: String?

    var body: some View {
        ZStack {
            Color.white
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else if let error {
                Text(error).font(.caption2).foregroundStyle(.gray).multilineTextAlignment(.center).padding(6)
            } else {
                ProgressView().tint(.gray)
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
        .task(id: version) { await load() }
    }

    private func load() async {
        do {
            let data = try await session.displayFrame(display, board: board)
            guard let drawn = UIImage(data: data) else { throw HobClient.Failure(status: 0, message: "Not a picture.") }
            image = drawn
            error = nil
        } catch {
            if !Task.isCancelled && image == nil { self.error = "Not drawn yet" }
        }
    }
}

/// One display: what it shows, its rotation slot by slot, the posts on it,
/// the boards it could show, and who can see it.
struct DisplayView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var display: HouseDisplay?
    @State private var loadError: String?
    @State private var failure: String?
    @State private var working = false
    @State private var editing: EditedSlot?
    @State private var audience = ""

    /// A slot being edited, by its place in the rotation.
    private struct EditedSlot: Identifiable {
        let id: Int
        var slot: HouseDisplay.Slot
    }

    var body: some View {
        Group {
            if let display {
                content(display)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(display?.name ?? "Display")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if display?.rotation?.isEmpty == false { EditButton() } }
        .task { await load() }
        .alert("Not done", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .sheet(item: $editing) { edited in
            SlotEditor(slot: edited.slot) { changed in
                guard var rotation = display?.rotation, rotation.indices.contains(edited.id) else { return }
                rotation[edited.id] = changed
                Task { await change { try await session.update(display: id, rotation: rotation) } }
            }
        }
    }

    private func content(_ display: HouseDisplay) -> some View {
        List {
            if display.open == false {
                Section {
                    Text("\(display.name) is a \(display.realm) display, above this key's clearance: what is on it is not shown here.")
                        .foregroundStyle(.secondary)
                }
            }
            if let showing = display.showing { now(display, showing) }
            if display.open != false && display.isScreen {
                rotation(display)
                boards(display)
            }
            if let posts = display.posts, !posts.isEmpty { self.posts(posts) }
            if display.open != false, display.palettes != nil { settings(display) }
            who(display)
            Section("The device") {
                Field("Model", ([display.model] + display.roles + (display.status == "active" ? [] : [display.status])).joined(separator: " · "))
                Field("Owner", display.owner)
                Field("Last seen", display.lastSeenAt.map { $0.formatted(.relative(presentation: .named)) } ?? "never")
                Field("Next wake", display.nextWakeAt.map { "by \($0.formatted(date: .omitted, time: .shortened))" })
                Field("Battery", display.batteryMv.map { String(format: "%.2f V", Double($0) / 1000) })
                Field("Signal", display.rssi.map { "\($0) dBm" })
                Field("Firmware", display.firmware)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load() }
        .disabled(working)
    }

    private func now(_ display: HouseDisplay, _ showing: HouseDisplay.Showing) -> some View {
        Section {
            DisplayFrame(display: display.id, aspect: display.aspect, version: showing.frame ?? showing.source)
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 8, trailing: 12))
                .accessibilityLabel("What \(display.name) shows: \(showing.title)")
            VStack(alignment: .leading, spacing: 2) {
                Text(showing.title).font(.headline)
                Text("\(source(showing)) · \(span(showing.remaining)) more").font(.subheadline).foregroundStyle(.secondary)
            }
            if showing.rotates && (display.rotation?.count ?? 0) > 1 {
                Button("Next board", systemImage: "forward.end") { Task { await change { try await session.next(display: id) } } }
            }
            if let post = showing.post {
                Button("Take it down", systemImage: "arrow.uturn.backward") { Task { await change { try await session.clear(post: post, on: id) } } }
            }
        } header: {
            Text("Showing")
        } footer: {
            if let wake = display.nextWakeAt {
                Text("The screen itself changes at its next wake, by \(wake.formatted(date: .omitted, time: .shortened)).")
            }
        }
    }

    private func source(_ showing: HouseDisplay.Showing) -> String {
        if showing.post != nil { return showing.rotates ? "a post, in the rotation" : "a post, instead of the rotation" }
        return showing.kind == "board" ? "from the rotation" : showing.kind
    }

    private func rotation(_ display: HouseDisplay) -> some View {
        let slots = display.rotation ?? []
        return Section {
            ForEach(Array(slots.enumerated()), id: \.offset) { place, slot in
                Button { editing = EditedSlot(id: place, slot: slot) } label: { row(slot) }
                    .tint(.primary)
                    .swipeActions(edge: .leading) {
                        if slot.missing != true && display.status == "active" {
                            Button("Show now", systemImage: "play") { Task { await change { try await session.show(board: slot.board, on: id, ttl: 600) } } }
                                .tint(.blue)
                        }
                    }
            }
            .onMove { from, to in
                var moved = slots
                moved.move(fromOffsets: from, toOffset: to)
                Task { await change { try await session.update(display: id, rotation: moved) } }
            }
            .onDelete { gone in
                var kept = slots
                kept.remove(atOffsets: gone)
                Task { await change { try await session.update(display: id, rotation: kept) } }
            }
            if slots.isEmpty { Text("Empty, so it shows the clock.").foregroundStyle(.secondary) }
        } header: {
            Text("Rotation")
        } footer: {
            Text(slots.isEmpty ? "Add a board from those below."
                 : "The boards it goes round, in order. Tap one to change when it is up, swipe to remove it or show it now, and Edit to reorder.")
        }
    }

    private func row(_ slot: HouseDisplay.Slot) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.board).fontWeight(slot.on == true ? .semibold : .regular)
                Text(([span(slot.seconds)] + [slot.when?.words, slot.by.map { "by \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if slot.missing == true {
                Text("skipped").font(.caption.weight(.semibold)).foregroundStyle(.red)
            } else if slot.on == true {
                Text("up now").font(.caption.weight(.semibold)).foregroundStyle(.green)
            } else if slot.open == false {
                Text("not now").font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }

    private func boards(_ display: HouseDisplay) -> some View {
        let turning = Set((display.rotation ?? []).map(\.board))
        return Section {
            ForEach(display.boards ?? []) { board in
                NavigationLink(value: Route.displayBoard(name: board.name, display: display.id)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(board.name)
                            Text([board.kind, board.realm, board.owner].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if turning.contains(board.name) { Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary).accessibilityLabel("In the rotation") }
                    }
                }
                .swipeActions(edge: .leading) {
                    if !turning.contains(board.name) {
                        Button("Add", systemImage: "plus") { Task { await change { try await session.add(board: board.name, toRotationOf: id) } } }
                            .tint(.green)
                    }
                    if display.status == "active" {
                        Button("Show now", systemImage: "play") { Task { await change { try await session.show(board: board.name, on: id, ttl: 600) } } }
                            .tint(.blue)
                    }
                }
            }
            if (display.boards ?? []).isEmpty { Text("No board is at or below \(display.realm).").foregroundStyle(.secondary) }
        } header: {
            Text("Boards it can show")
        } footer: {
            Text("Open one to see it as this screen draws it, add it to the rotation, or show it for a while.")
        }
    }

    private func posts(_ posts: [HouseDisplay.Post]) -> some View {
        Section {
            ForEach(posts) { post in
                VStack(alignment: .leading, spacing: 2) {
                    Text(post.title)
                    Text([post.author, post.role == "reader" ? "for the reader" : post.priority, "until \(post.until.formatted(date: .abbreviated, time: .shortened))"]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Take down", systemImage: "trash", role: .destructive) { Task { await change { try await session.clear(post: post.id, on: id) } } }
                }
            }
        } header: {
            Text("Posts")
        } footer: {
            Text("What agents and people have put on it, until each expires. Swipe to take one down.")
        }
    }

    /// The way it hangs, its inks, and the longest it sleeps. A choice is sent as it is made.
    private func settings(_ display: HouseDisplay) -> some View {
        let palettes = display.palettes ?? []
        let sleeps = (HouseDisplay.sleeps + [display.maxSleep ?? 300]).uniqued().sorted()
        return Section {
            Picker("Hangs", selection: Binding(get: { display.rotate ?? 0 }, set: { turn in set(DisplaySettings(rotate: turn)) })) {
                ForEach(HouseDisplay.turns, id: \.degrees) { Text($0.words).tag($0.degrees) }
            }
            if palettes.count > 1 {
                Picker("Drawn in", selection: Binding(get: { display.palette ?? palettes[0] }, set: { ink in set(DisplaySettings(palette: ink)) })) {
                    ForEach(palettes, id: \.self) { Text(HouseDisplay.inks($0)).tag($0) }
                }
            } else if let palette = display.palette {
                Field("Drawn in", HouseDisplay.inks(palette))
            }
            Picker("Sleeps at most", selection: Binding(get: { display.maxSleep ?? 300 }, set: { seconds in set(DisplaySettings(maxSleep: seconds)) })) {
                ForEach(sleeps, id: \.self) { Text(HouseDisplay.sleep($0)).tag($0) }
            }
        } header: {
            Text("Settings")
        } footer: {
            Text("A quarter turn lays its boards out the other way up. Fewer inks than the panel has is a quicker, cleaner redraw. A shorter sleep shows a new post sooner and costs battery. The screen changes at its next wake.")
        }
    }

    private func set(_ settings: DisplaySettings) {
        Task { await change { try await session.update(display: id, settings: settings) } }
    }

    private func who(_ display: HouseDisplay) -> some View {
        let trimmed = audience.trimmingCharacters(in: .whitespacesAndNewlines)
        return Section {
            TextField("Who can see it", text: $audience, axis: .vertical)
                .lineLimit(1...5)
                .accessibilityLabel("Who can see \(display.name)")
            if trimmed != (display.audience ?? "") {
                Button("Save") { Task { await change { try await session.update(display: id, audience: trimmed) } } }
            }
            ForEach(display.releasedToBy ?? [], id: \.self) { reach in
                NavigationLink(value: Route.grant(reach.grant)) {
                    Label("\(reach.agent) · \(reach.capability)", systemImage: "arrow.down.to.line").font(.footnote)
                }
            }
        } header: {
            Text("Who can see it")
        } footer: {
            Text((display.releasedToBy ?? []).isEmpty
                 ? "No grant releases onto it from a higher realm."
                 : "These grants can release onto it from a higher realm. Whoever reads what they send is told who can see it.")
        }
    }

    private func load() async {
        do {
            let loaded = try await session.display(id)
            if display == nil || audience.trimmingCharacters(in: .whitespacesAndNewlines) == (display?.audience ?? "") { audience = loaded.audience ?? "" }
            display = loaded
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    /// One change, answered with the display as it now stands.
    private func change(_ action: () async throws -> HouseDisplay) async {
        working = true
        defer { working = false }
        do {
            let changed = try await action()
            display = changed
            audience = changed.audience ?? ""
        } catch {
            failure = error.localizedDescription
            await load()
        }
    }
}

/// When one slot of a rotation is up: how long each turn, and in which
/// window of the week.
private struct SlotEditor: View {
    let slot: HouseDisplay.Slot
    let save: (HouseDisplay.Slot) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var seconds = 300
    @State private var timed = false
    @State private var from = Date()
    @State private var to = Date()
    @State private var days: Set<String> = []

    private static let turns = [30, 60, 120, 300, 600, 900, 1800, 3600]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Each turn", selection: $seconds) {
                        ForEach((Self.turns + [slot.seconds]).sorted().uniqued(), id: \.self) { Text(span($0)).tag($0) }
                    }
                }
                Section {
                    Toggle("Only at certain times", isOn: $timed)
                    if timed {
                        DatePicker("From", selection: $from, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $to, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("In the household's time. A start after the end runs overnight.")
                }
                Section {
                    HStack(spacing: 4) {
                        ForEach(HouseDisplay.Window.days, id: \.self) { day in
                            Button(String(day.prefix(2)).capitalized) {
                                if days.contains(day) { days.remove(day) } else { days.insert(day) }
                            }
                            .buttonStyle(.bordered)
                            .tint(days.contains(day) ? .accentColor : .secondary)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(day)
                            .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
                        }
                    }
                    .font(.footnote)
                } header: {
                    Text("Days")
                } footer: {
                    Text(days.isEmpty ? "Every day." : "Only on the days chosen.")
                }
                if let until = slot.until { Section { Field("Leaves the rotation", until) } }
            }
            .navigationTitle(slot.board)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(edited)
                        dismiss()
                    }
                    .disabled(timed && Self.clock(from) == Self.clock(to))
                }
            }
            .onAppear(perform: fill)
        }
        .presentationDetents([.medium, .large])
    }

    private var edited: HouseDisplay.Slot {
        var changed = HouseDisplay.Slot(board: slot.board, seconds: seconds, until: slot.until, by: slot.by)
        let chosen = HouseDisplay.Window.days.filter(days.contains)
        if timed || !chosen.isEmpty {
            changed.when = HouseDisplay.Window(days: chosen.isEmpty ? nil : chosen, from: timed ? Self.clock(from) : nil, to: timed ? Self.clock(to) : nil)
        }
        return changed
    }

    private func fill() {
        seconds = slot.seconds
        days = Set(slot.when?.days ?? [])
        if let start = slot.when?.from.flatMap(Self.time), let end = slot.when?.to.flatMap(Self.time) {
            timed = true
            from = start
            to = end
        } else {
            from = Self.time("09:00") ?? Date()
            to = Self.time("17:00") ?? Date()
        }
    }

    /// HH:MM, whatever the phone's own clock style.
    private static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private static func time(_ clock: String) -> Date? {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
    }
}

private extension Array where Element: Hashable {
    /// Without repeats, in order.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

/// Every board this key may see.
struct DisplayBoardsView: View {
    @Environment(Session.self) private var session
    @State private var boards: [DisplayBoard] = []
    @State private var loaded = false
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            ForEach(boards) { board in
                NavigationLink(value: Route.displayBoard(name: board.name, display: nil)) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(board.name)
                            Spacer()
                            Text(board.realm).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Text(([board.kind, board.owner].compactMap { $0 } + [(board.inRotations ?? []).isEmpty ? "in no rotation" : "on \((board.inRotations ?? []).joined(separator: ", "))"])
                            .joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay {
            if boards.isEmpty && loadError == nil {
                if loaded { ContentUnavailableView("No boards", systemImage: "square.grid.2x2", description: Text("Boards are made on hob's admin page, or by agents.")) } else { ProgressView() }
            }
        }
        .navigationTitle("Boards")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        do {
            boards = try await session.displayBoards()
            loadError = nil
            loaded = true
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// One board: as a screen draws it, what it is made of, and what to do
/// with it there. `display` is the screen it was reached from, if any.
struct DisplayBoardView: View {
    let name: String
    let display: String?

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var board: DisplayBoard?
    @State private var screen: HouseDisplay?
    @State private var screenID: String?
    @State private var loadError: String?
    @State private var failure: String?
    @State private var notice: String?
    @State private var working = false
    @State private var deleting = false

    private static let shows = [300, 600, 1800, 3600, 7200]

    var body: some View {
        Group {
            if let board {
                content(board)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .task(id: screenID) { await loadScreen() }
        .alert("Not done", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func content(_ board: DisplayBoard) -> some View {
        let screens = board.screens ?? []
        return List {
            Section {
                if let screen {
                    DisplayFrame(display: screen.id, board: board.name, aspect: screen.aspect, version: "\(screen.id) \(board.updatedAt?.timeIntervalSince1970 ?? 0)")
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 8, trailing: 12))
                        .accessibilityLabel("\(board.name) as \(screen.name) draws it")
                }
                if screens.count > 1 && display == nil {
                    Picker("Drawn for", selection: $screenID) {
                        ForEach(screens) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                if screens.isEmpty {
                    Text("No screen is at or above \(board.realm), so nothing can show it.").foregroundStyle(.secondary)
                }
            } footer: {
                if let screen { Text("As \(screen.name) draws it.") }
            }
            if let screen, screen.open != false {
                Section {
                    if screen.status == "active" {
                        Menu {
                            ForEach(Self.shows, id: \.self) { ttl in
                                Button("For \(span(ttl))") { Task { await act("\(board.name) goes up at \(screen.name)'s next wake.") { try await session.show(board: board.name, on: screen.id, ttl: ttl) } } }
                            }
                        } label: {
                            Label("Show it on \(screen.name) now", systemImage: "play")
                        }
                    }
                    if (screen.rotation ?? []).contains(where: { $0.board == board.name }) {
                        Label("In \(screen.name)'s rotation", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
                    } else {
                        Button("Add to \(screen.name)'s rotation", systemImage: "plus") {
                            Task { await act("Added to \(screen.name)'s rotation.") { try await session.add(board: board.name, toRotationOf: screen.id) } }
                        }
                    }
                } footer: {
                    if let notice { Text(notice) }
                }
                .disabled(working)
            }
            Section("The board") {
                Field("Kind", board.kind)
                Field("Realm", board.realm)
                Field("Owner", board.owner)
                Field("In the rotation of", (board.inRotations ?? []).isEmpty ? "no screen" : (board.inRotations ?? []).joined(separator: ", "))
                Field("Drawn again every", board.staleAfter.map { span($0) })
                Field("Changed", board.updatedAt.map { $0.formatted(.relative(presentation: .named)) })
                JSONBlock("Made of", board.config)
            }
            Section {
                Button("Delete \(board.name)", systemImage: "trash", role: .destructive) { deleting = true }
                    .confirmationDialog("Delete \(board.name)?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { Task { await delete() } }
                    } message: {
                        Text((board.inRotations ?? []).isEmpty ? "It is in no rotation." : "It also leaves the rotation of \((board.inRotations ?? []).joined(separator: ", ")).")
                    }
            }
            .disabled(working)
        }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            let loaded = try await session.displayBoard(name)
            board = loaded
            loadError = nil
            if screenID == nil { screenID = display ?? loaded.screens?.first?.id }
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func loadScreen() async {
        guard let screenID else { return }
        notice = nil
        screen = try? await session.display(screenID)
    }

    private func act(_ done: String, _ action: () async throws -> HouseDisplay) async {
        working = true
        defer { working = false }
        do {
            screen = try await action()
            notice = done
            board = (try? await session.displayBoard(name)) ?? board
        } catch {
            failure = error.localizedDescription
        }
    }

    private func delete() async {
        working = true
        defer { working = false }
        do {
            try await session.delete(displayBoard: name)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
