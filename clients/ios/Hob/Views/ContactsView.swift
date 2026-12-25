import Contacts
import ContactsUI
import SwiftUI

/// The phone's contacts, to pick who hob should know (PEOPLE.md, "From a
/// person's contacts"). hob says what became of each, and asks when a number
/// is already someone else's.
struct ContactsView: View {
    @Environment(Session.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var contacts: [PhoneContact]?
    @State private var refused = false
    @State private var selected: Set<String> = []
    @State private var results: [String: ContactReceipt.Result] = [:]
    @State private var realms: [String] = []
    @State private var realm = ""
    @State private var search = ""
    @State private var sending = false
    @State private var sharingMore = false
    @State private var loadError: String?
    @State private var importError: String?

    var body: some View {
        List {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let contacts, !contacts.isEmpty {
                if search.isEmpty { choices }
                ForEach(asking) { question($0) }
                Section {
                    ForEach(shown) { row($0) }
                } header: {
                    HStack {
                        Text(summary)
                        Spacer()
                        Button(allShownSelected ? "Select none" : "Select all") { toggleAll() }
                            .font(.footnote).textCase(nil).disabled(sending || shown.isEmpty)
                    }
                }
            }
        }
        .overlay { empty }
        .navigationTitle("Import Contacts")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, number or email")
        .autocorrectionDisabled()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if sending { ProgressView() } else {
                    Button(selected.isEmpty ? "Import" : "Import \(selected.count)") { Task { await importSelected() } }
                        .disabled(selected.isEmpty || realm.isEmpty)
                }
            }
        }
        .modifier(MoreContacts(isPresented: $sharingMore) { Task { await load() } })
        .failure("Not all imported", $importError)
        .task { await load() }
    }

    private var choices: some View {
        Section {
            if !realms.isEmpty {
                Picker("Realm", selection: $realm) {
                    ForEach(realms, id: \.self) { Text(JSONValue.label($0)).tag($0) }
                }
                .disabled(sending)
            }
            if #available(iOS 18, *), ContactReader.status == .limited {
                Button("Share more contacts with Hob") { sharingMore = true }
            }
        } footer: {
            Text("Names, numbers, email addresses, birthdays and anniversaries of the people you pick are sent to hob, and nothing else. Anyone, and any agent, cleared for this realm can see someone new. Someone hob already knows stays in the realm they are in, and what is added to them goes there too.")
        }
    }

    // MARK: Rows

    private func row(_ contact: PhoneContact) -> some View {
        Button {
            if selected.remove(contact.id) == nil { selected.insert(contact.id) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.name).foregroundStyle(Color.primary)
                    outcome(contact).font(.caption)
                }
                Spacer()
                Image(systemName: selected.contains(contact.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected.contains(contact.id) ? Color.accentColor : Color.secondary)
            }
        }
        .disabled(sending)
        .accessibilityAddTraits(selected.contains(contact.id) ? .isSelected : [])
    }

    @ViewBuilder
    private func outcome(_ contact: PhoneContact) -> some View {
        if let result = results[contact.id] {
            switch result.outcome {
            case .created: note("Added", result)
            case .updated: note("Filled in", result)
            case .unchanged: note("Already on hob", result)
            case .unsure: Text("Needs an answer, above").foregroundStyle(.orange)
            case .refused: Text("Not added: \(result.reason ?? "hob refused it")").foregroundStyle(.red)
            }
        } else {
            Text(contact.handles.map(\.address).joined(separator: ", ")).lineLimit(1).foregroundStyle(Color.secondary)
        }
    }

    private func note(_ what: String, _ result: ContactReceipt.Result) -> some View {
        let without = (result.leftOut ?? []).map { "\($0.address) (\($0.reason))" }
        return Text(what + (without.isEmpty ? "" : ", without " + without.joined(separator: ", "))).foregroundStyle(Color.secondary)
    }

    private func question(_ contact: PhoneContact) -> some View {
        let people = results[contact.id]?.people ?? []
        return Section {
            ForEach(people) { person in
                Button("Same person as \(person.displayName)") { Task { await answer(contact, person.id) } }
            }
            Button("Someone else") { Task { await answer(contact, "new") } }
        } header: {
            Text("Who is \(contact.name)?")
        } footer: {
            Text(people.map { "On hob, \($0.handles.formatted(.list(type: .and))) \($0.handles.count == 1 ? "is" : "are") \($0.displayName)'s." }.joined(separator: " "))
        }
        .disabled(sending)
    }

    @ViewBuilder
    private var empty: some View {
        if refused {
            ContentUnavailableView {
                Label("Hob can't see your contacts", systemImage: "person.crop.circle.badge.xmark")
            } description: {
                Text("Allow it under Contacts in Hob's settings.")
            } actions: {
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            }
        } else if let contacts {
            if contacts.isEmpty {
                ContentUnavailableView {
                    Label("No contacts to import", systemImage: "person.crop.circle")
                } description: {
                    Text("Only contacts with a number or an email address can be.")
                } actions: {
                    if #available(iOS 18, *), ContactReader.status == .limited {
                        Button("Share more contacts with Hob") { sharingMore = true }
                    }
                }
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        } else if loadError == nil {
            ProgressView()
        }
    }

    // MARK: What is on screen

    private var shown: [PhoneContact] {
        (contacts ?? []).filter { search.isEmpty || $0.matches(search) }
    }

    private var asking: [PhoneContact] {
        search.isEmpty ? (contacts ?? []).filter { results[$0.id]?.outcome == .unsure } : []
    }

    private var allShownSelected: Bool { !shown.isEmpty && shown.allSatisfy { selected.contains($0.id) } }

    private var summary: String {
        guard !results.isEmpty else { return "\(shown.count) contact\(shown.count == 1 ? "" : "s")" }
        let counts = Dictionary(grouping: results.values, by: \.outcome).mapValues(\.count)
        return [(ContactReceipt.Outcome.created, "added"), (.updated, "filled in"), (.unchanged, "already there"), (.unsure, "to answer"), (.refused, "not added")]
            .compactMap { outcome, words in counts[outcome].map { "\($0) \(words)" } }.joined(separator: ", ")
    }

    private func toggleAll() {
        if allShownSelected { selected.subtract(shown.map(\.id)) } else { selected.formUnion(shown.map(\.id)) }
    }

    // MARK: Doing it

    private func load() async {
        guard await ContactReader.allowed() else {
            refused = true
            return
        }
        refused = false
        do {
            let found = try await ContactReader.all()
            contacts = found
            selected.formIntersection(found.map(\.id))
            if realms.isEmpty {
                realms = try await session.reading { try await $0.people(search: "") }.realms ?? []
                realm = realms.contains("personal") ? "personal" : realms.last ?? ""
            }
            loadError = realms.isEmpty ? "This hob can't take contacts yet." : nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    /// A batch at a time: what has gone is done, whatever happens to the rest.
    private func importSelected() async {
        let chosen = (contacts ?? []).filter { selected.contains($0.id) }
        for start in stride(from: 0, to: chosen.count, by: ContactImport.limit) {
            guard await send(Array(chosen[start..<min(start + ContactImport.limit, chosen.count)])) else { return }
        }
    }

    private func answer(_ contact: PhoneContact, _ person: String) async {
        await send([contact], as: person)
    }

    @discardableResult
    private func send(_ batch: [PhoneContact], as person: String? = nil) async -> Bool {
        sending = true
        defer { sending = false }
        do {
            let cards = ContactImport(cards: batch.map { $0.card(as: person) }, realm: realm)
            let receipt = try await session.reading { try await $0.importContacts(cards) }
            for (contact, result) in zip(batch, receipt.results) {
                results[contact.id] = result
                selected.remove(contact.id)
            }
            return true
        } catch {
            importError = error.localizedDescription
            return false
        }
    }
}

/// iOS 18's sheet for sharing more contacts, where only some are shared.
private struct MoreContacts: ViewModifier {
    @Binding var isPresented: Bool
    let done: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.contactAccessPicker(isPresented: $isPresented) { _ in done() }
        } else {
            content
        }
    }
}
