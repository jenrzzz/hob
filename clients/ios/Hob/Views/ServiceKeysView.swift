import SwiftUI

/// Where a gofer browsing key may go.
struct GoferKeysView: View {
    @Environment(Session.self) private var session
    @State private var keys: GoferKeys?
    @State private var edit = GoferKeyEdit()
    @State private var loading = false
    @State private var saving = false
    @State private var saved: String?
    @State private var loadError: String?
    @State private var actionError: String?

    var body: some View {
        Form {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let keys {
                if keys.browsers.isEmpty {
                    Text("No gofer browsers are registered").foregroundStyle(.secondary)
                } else {
                    fields(keys)
                }
                KeyHistory(changes: keys.history)
            }
        }
        .overlay { if keys == nil && loadError == nil { ProgressView() } }
        .disabled(saving)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Gofer keys")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else { Button("Save") { Task { await save() } }.disabled(edit.keyName.isEmpty) }
            }
        }
        .task { if keys == nil { await load() } }
        .failure("Not done", $actionError)
    }

    @ViewBuilder
    private func fields(_ keys: GoferKeys) -> some View {
        Section {
            Picker("Browser", selection: $edit.browser) { ForEach(keys.browsers, id: \.self) { Text($0).tag($0) } }
            TextField("Key name", text: $edit.keyName).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Load the key it uses now") { Task { await current() } }.disabled(loading)
        } footer: {
            Text("gofer only says what this browser's own key has. For any other key, enter every domain it should keep.")
        }
        Section {
            Toggle("Unrestricted", isOn: $edit.unrestricted)
            if !edit.unrestricted {
                TextField("One domain per line", text: $edit.domains, axis: .vertical).lineLimit(4...12).jsonEntry().accessibilityLabel("Domains")
            }
        } header: {
            Text("Domains")
        } footer: {
            Text(edit.unrestricted ? "The key may go anywhere." : "This replaces the whole list.")
        }
        Section {
            TextField("Why (optional)", text: $edit.rationale, axis: .vertical)
            if let saved { Label(saved, systemImage: "checkmark.circle").foregroundStyle(.green) }
        }
    }

    private func load() async {
        do {
            let fresh = try await session.reading { try await $0.goferKeys() }
            keys = fresh
            if edit.browser.isEmpty { edit.browser = fresh.browsers.first ?? "" }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func current() async {
        loading = true
        defer { loading = false }
        do {
            let key = try await session.reading { [edit] in try await $0.goferKey(of: edit.browser) }
            edit.keyName = key.name
            edit.domains = (key.domains ?? []).joined(separator: "\n")
            edit.unrestricted = (key.domains ?? []).isEmpty
            saved = nil
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var sent = edit
        if sent.unrestricted { sent.domains = "" }
        do {
            let change = try await session.withPasskey { [sent] in try await $0.update(gofer: sent) }
            saved = "\(change.keyName) is now \(change.after)"
            edit.rationale = ""
            await load()
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
    }
}

/// What each herald key may do, and whose messages it may see.
struct HeraldKeysView: View {
    @Environment(Session.self) private var session
    @State private var keys: HeraldKeys?
    @State private var lists: [String: Result<[HeraldKey], any Error>] = [:]
    @State private var editing: HeraldKeyEdit?
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let keys {
                if keys.heralds.isEmpty { Text("No heralds are registered").foregroundStyle(.secondary) }
                ForEach(keys.heralds, id: \.self) { herald in
                    Section(herald) { list(herald) }
                }
                KeyHistory(changes: keys.history)
            }
        }
        .overlay { if keys == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Herald keys")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { HeraldKeyEditor(edit: $0) { await load() } }
        .refreshable { await load() }
        .task { if keys == nil { await load() } }
    }

    @ViewBuilder
    private func list(_ herald: String) -> some View {
        switch lists[herald] {
        case .success(let found):
            if found.isEmpty { Text("No keys").foregroundStyle(.secondary) }
            ForEach(found) { key in
                Button { editing = HeraldKeyEdit(backend: herald, key: key) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent(key.name, value: key.permissions.joined(separator: ", "))
                        Text(key.unscoped ? "every chat" : (key.chats + key.handles).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                .accessibilityHint("Edit")
            }
        case .failure(let error): Label(error.localizedDescription, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        case nil: ProgressView()
        }
    }

    private func load() async {
        do {
            let fresh = try await session.reading { try await $0.heraldKeys() }
            keys = fresh
            loadError = nil
            // One herald that is down says so in its own section.
            for herald in fresh.heralds {
                do {
                    lists[herald] = .success(try await session.reading { try await $0.heraldKeys(on: herald) })
                } catch {
                    if Task.isCancelled { return }
                    lists[herald] = .failure(error)
                }
            }
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

private struct HeraldKeyEditor: View {
    @State var edit: HeraldKeyEdit
    let changed: () async -> Void

    @Environment(Session.self) private var session

    var body: some View {
        ChangeSheet(title: edit.keyName, action: "Save", ready: !edit.permissions.isEmpty) {
            var sent = edit
            if sent.unscoped { (sent.chats, sent.handles) = ("", "") }
            try await session.withPasskey { [sent] in _ = try await $0.update(herald: sent) }
            await changed()
        } fields: {
            Section("May") {
                permission("Read messages", "read")
                permission("Send messages", "send")
            }
            Section {
                Toggle("Every chat", isOn: $edit.unscoped)
                if !edit.unscoped {
                    VStack(alignment: .leading) {
                        Text("Chats, by id, one per line").font(.caption).foregroundStyle(.secondary)
                        TextField("any;+;chat8273…", text: $edit.chats, axis: .vertical).lineLimit(2...8).jsonEntry().accessibilityLabel("Chats")
                    }
                    VStack(alignment: .leading) {
                        Text("People, by number or address, one per line").font(.caption).foregroundStyle(.secondary)
                        TextField("+15551234567", text: $edit.handles, axis: .vertical).lineLimit(2...8).jsonEntry().accessibilityLabel("Handles")
                    }
                }
            } header: {
                Text("Sees")
            } footer: {
                Text(edit.unscoped ? "The key sees every chat on this herald." : "This replaces everything the key sees now.")
            }
            Section { TextField("Why (optional)", text: $edit.rationale, axis: .vertical) }
        }
    }

    private func permission(_ label: String, _ name: String) -> some View {
        Toggle(label, isOn: Binding(get: { edit.permissions.contains(name) }, set: { on in
            edit.permissions.removeAll { $0 == name }
            if on { edit.permissions.append(name) }
        }))
    }
}

private struct KeyHistory: View {
    let changes: [KeyChange]

    var body: some View {
        Section("Recent changes") {
            if changes.isEmpty { Text("None recorded").foregroundStyle(.secondary) }
            ForEach(changes) { change in
                VStack(alignment: .leading, spacing: 4) {
                    Text([change.keyName, change.where].compactMap { $0 }.joined(separator: " on "))
                    Text(change.before ?? "unknown before").strikethrough(change.before != nil).font(.footnote).foregroundStyle(.secondary)
                    Text(change.after).font(.footnote)
                    if let why = change.rationale { Text(why).font(.footnote).italic() }
                    Text([change.by, change.at.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
