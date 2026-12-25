import SwiftUI

/// Who the household knows: what is open with them first, then everyone.
struct PeopleView: View {
    @Environment(Session.self) private var session
    @State private var loops: PeopleLoops?
    @State private var list: PeopleList?
    @State private var search = ""
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if search.isEmpty, let loops, !loops.loops.isEmpty {
                Section("Open loops (\(loops.matched))") {
                    ForEach(loops.loops) { loop in
                        if let person = loop.person {
                            NavigationLink(value: Route.person(person.id)) { LoopRow(loop: loop, named: true) }
                        } else {
                            LoopRow(loop: loop, named: true)
                        }
                    }
                }
            }
            if let list, !list.people.isEmpty {
                Section {
                    ForEach(list.people) { person in
                        NavigationLink(value: Route.person(person.id)) { row(person) }
                    }
                } header: {
                    Text(search.isEmpty ? "Everyone" : "Matches")
                } footer: {
                    if list.matched > list.people.count { Text("\(list.matched - list.people.count) more; search to find them.") }
                }
            }
        }
        .overlay {
            if let list, list.people.isEmpty {
                if search.isEmpty { ContentUnavailableView("No one yet", systemImage: "person.2") } else { ContentUnavailableView.search(text: search) }
            } else if list == nil && loadError == nil {
                ProgressView()
            }
        }
        .navigationTitle("People")
        .toolbar {
            NavigationLink(value: Route.contacts) { Label("Import contacts", systemImage: "person.crop.circle.badge.plus") }
        }
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, alias or handle")
        .autocorrectionDisabled()
        .refreshable { await load() }
        .task(id: search) {
            // Let typing settle before asking hob.
            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            if !Task.isCancelled { await load() }
        }
    }

    private func row(_ person: PeopleList.Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(person.displayName)
                if person.automated == true { WardBadge(text: "automated", color: .secondary) }
                Spacer()
                if person.openLoops > 0 { WardBadge(text: "\(person.openLoops) open", color: .orange) }
            }
            let detail = [person.circles.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") },
                          person.contact?.lastContactAt.map { "last contact \($0.formatted(.relative(presentation: .named)))" },
                          person.contact?.quiet == true ? "gone quiet" : nil].compactMap { $0 }.joined(separator: " · ")
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func load() async {
        do {
            async let loops = session.reading { try await $0.peopleLoops() }
            async let list = session.reading { [search] in try await $0.people(search: search) }
            let (freshLoops, freshList) = try await (loops, list)
            self.loops = freshLoops
            self.list = freshList
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

struct LoopRow: View {
    let loop: PeopleLoop
    var named = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(named ? loop.who : JSONValue.label(loop.kind))
            Text([named ? loop.kind.replacingOccurrences(of: "_", with: " ") : nil, loop.channel, "\(loop.ageDays)d", loop.whose,
                  loop.state == "snoozed" ? loop.snoozedUntil.map { "snoozed until \($0.formatted(date: .abbreviated, time: .omitted))" } : nil]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            if let summary = loop.summary, !summary.isEmpty { Text(summary).font(.subheadline) }
        }
    }
}

/// One person: how to reach them, how often they are heard from, what is
/// open, what has been written down, and what happened lately.
struct PersonView: View {
    let id: String

    @Environment(Session.self) private var session
    @State private var brief: PersonBrief?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let brief {
                form(brief)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(brief?.person.displayName ?? "Person")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .refreshable { await load() }
    }

    private func form(_ brief: PersonBrief) -> some View {
        Form {
            Section {
                if brief.person.automated == true { Label("Automated, not a person", systemImage: "gearshape.2") }
                Field("Also", brief.person.names.joined(separator: ", "))
                ForEach(brief.person.handles, id: \.self) { handle in
                    VStack(alignment: .leading, spacing: 2) {
                        Text([handle.label ?? "Handle", handle.opensLoops == false ? "opens no loops" : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(handle.address).textSelection(.enabled)
                    }
                }
                Field("Circles", brief.groups.map(\.name).joined(separator: ", "))
                Field("Realm", [brief.person.realm, brief.person.whose ?? "the household's"].joined(separator: " · "))
                Field("Merged from", brief.mergedFrom.joined(separator: ", "))
            }
            Section("Contact") {
                Field("Last heard from", brief.contact.lastInboundAt.map(when) ?? "Never")
                Field("Last reached", brief.contact.lastOutboundAt.map(when) ?? "Never")
                Field("Rhythm", rhythm(brief))
                if brief.contact.quiet == true { Label("Gone quiet", systemImage: "moon.zzz").foregroundStyle(.orange) }
            }
            if !brief.upcomingDates.isEmpty {
                Section("Coming up") {
                    ForEach(brief.upcomingDates, id: \.self) { date in
                        LabeledContent(JSONValue.label(date.kind), value: date.inDays == 0 ? "today" : "\(date.next), in \(date.inDays)d")
                    }
                }
            }
            if !brief.openLoops.isEmpty {
                Section("Open loops") { ForEach(brief.openLoops) { LoopRow(loop: $0) } }
            }
            if !brief.notes.isEmpty {
                Section("Notes") {
                    ForEach(brief.notes) { note in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.body).textSelection(.enabled)
                            Text([note.by.principal, note.at.map(when), note.realm].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !brief.mutual.isEmpty {
                Section("Knows") {
                    ForEach(brief.mutual) { other in NavigationLink(other.displayName, value: Route.person(other.id)) }
                }
            }
            Section("Recent") {
                if brief.recentEvents.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                ForEach(brief.recentEvents) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        Text([event.kind.replacingOccurrences(of: "_", with: " "), event.direction, event.channel].compactMap { $0 }.joined(separator: " · "))
                        if let summary = event.summary { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
                        Text([event.at.map(when), event.source?.by ?? event.source?.kind].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func rhythm(_ brief: PersonBrief) -> String {
        guard let days = brief.contact.expectedDays else { return "Not enough history" }
        return "Every \(days) day\(days == 1 ? "" : "s")" + (brief.person.cadenceDays != nil ? ", set by a person" : "")
    }

    private func when(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }

    private func load() async {
        do {
            brief = try await session.reading { [id] in try await $0.person(id) }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}
