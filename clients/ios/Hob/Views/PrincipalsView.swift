import SwiftUI

/// Everyone who holds hob keys: the frozen first, then by kind.
struct PrincipalsView: View {
    @Environment(Session.self) private var session
    @State private var list: PrincipalList?
    @State private var adding = false
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let list {
                section("Frozen", list.principals.filter { $0.frozenAt != nil })
                ForEach(list.kinds, id: \.self) { kind in
                    section(Self.plural(kind), list.principals.filter { $0.kind == kind && $0.frozenAt == nil })
                }
            }
        }
        .overlay { if list == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Keys")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Add a principal", systemImage: "plus") { adding = true }.disabled(list == nil) }
        .sheet(isPresented: $adding) {
            if let list { NewPrincipalView(kinds: list.kinds, realms: list.realms) { await load() } }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private static func plural(_ kind: String) -> String {
        switch kind {
        case "human": "People"
        default: JSONValue.label(kind) + "s"
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ principals: [Principal]) -> some View {
        if !principals.isEmpty {
            Section(title) {
                ForEach(principals) { principal in
                    NavigationLink(value: Route.principal(principal.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(principal.name)
                                if principal.frozenAt != nil { Image(systemName: "snowflake").foregroundStyle(.red).accessibilityLabel("Frozen") }
                            }
                            Text(["up to \(principal.maxClearance)", "\(principal.keys.count) key\(principal.keys.count == 1 ? "" : "s")",
                                  principal.keys.compactMap(\.lastUsedAt).max().map { "used \($0.formatted(.relative(presentation: .named)))" }]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            list = try await session.reading { try await $0.principals() }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// One principal: lift a freeze, and mint, rotate and revoke its keys.
struct PrincipalView: View {
    let id: Int

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var list: PrincipalList?
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var working = false
    @State private var minted: MintedKey?
    @State private var minting = false
    @State private var unfreezing = false
    @State private var deleting = false

    private var principal: Principal? { list?.principals.first { $0.id == id } }

    var body: some View {
        Group {
            if let list, let principal {
                form(principal, list)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else if list != nil {
                ContentUnavailableView("No such principal", systemImage: "person.slash")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(principal?.name ?? "Principal")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: id) { await load() }
        .failure("Not done", $actionError)
        .sheet(item: $minted) { MintedKeyView(minted: $0) }
        .sheet(isPresented: $minting) {
            if let list, let principal {
                MintKeyView(principal: principal, clearances: list.clearances(for: principal)) { key in
                    minted = nil
                    await load()
                    // Once the form is gone: two sheets cannot be up at once.
                    try? await Task.sleep(for: .milliseconds(600))
                    minted = key
                }
            }
        }
    }

    private func form(_ principal: Principal, _ list: PrincipalList) -> some View {
        Form {
            if let since = principal.frozenAt {
                Section {
                    Label("Frozen \(since.formatted(.relative(presentation: .named)))", systemImage: "snowflake").foregroundStyle(.red)
                    Field("Why", principal.freezeReason)
                    Button("Unfreeze") { unfreezing = true }
                        .confirmationDialog("Unfreeze \(principal.name)?", isPresented: $unfreezing, titleVisibility: .visible) {
                            Button("Unfreeze") { Task { await act { _ = try await $0.unfreeze(principal: id) } } }
                        } message: {
                            Text("Every capability it held before is back at once.")
                        }
                } footer: {
                    Text("Everything it asks for is denied until a person lifts this.")
                }
            }
            Section {
                LabeledContent("Kind", value: principal.kind)
                LabeledContent("Clearance", value: "up to \(principal.maxClearance)")
                if principal.signsIn { LabeledContent("Sign-in", value: "Linked to a passkey") }
            }
            Section {
                if principal.keys.isEmpty { Text("No keys").foregroundStyle(.secondary) }
                ForEach(principal.keys) { key in
                    KeyRow(owner: principal.name, key: key, rotate: { await act { minted = try await $0.rotate(key: key.id) } },
                           revoke: { await act(sensitive: false) { try await $0.revoke(key: key.id) } })
                }
                Button("Mint a key…") { minting = true }
            } header: {
                Text("Keys")
            }
            if principal.keys.isEmpty && !principal.signsIn {
                Section {
                    Button("Delete \(principal.name)", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete \(principal.name)?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { Task { await delete() } }
                        } message: {
                            Text("This cannot be undone.")
                        }
                } footer: {
                    Text("Only one that was never used can be deleted. hob keeps the record of any other.")
                }
            }
        }
        .disabled(working)
    }

    private func load() async {
        do {
            list = try await session.reading { try await $0.principals() }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func delete() async {
        working = true
        defer { working = false }
        do {
            try await session.withPasskey { try await $0.delete(principal: id) }
            dismiss()
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func act(sensitive: Bool = true, _ work: (HobClient) async throws -> Void) async {
        working = true
        defer { working = false }
        do {
            if sensitive { try await session.withPasskey(work) } else { try await session.reading(work) }
            await load()
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
    }
}

private struct KeyRow: View {
    let owner: String
    let key: Principal.Key
    let rotate: () async -> Void
    let revoke: () async -> Void
    @State private var rotating = false
    @State private var revoking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(key.surface)
                Text([key.clearance, key.asks.map { "asks \($0)" }, "made \(key.createdAt.formatted(date: .abbreviated, time: .omitted))",
                      key.lastUsedAt.map { "used \($0.formatted(.relative(presentation: .named)))" } ?? "never used"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if key.current {
                Text("This app's own key. Sign in again or sign out from Settings.").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack {
                    Button("Rotate") { rotating = true }
                        .confirmationDialog("Rotate \(owner)'s \(key.surface) key?", isPresented: $rotating, titleVisibility: .visible) {
                            Button("Rotate") { Task { await rotate() } }
                        } message: {
                            Text("Every \(key.surface) key of theirs stops working now, and you are shown a new one.")
                        }
                    Button("Revoke", role: .destructive) { revoking = true }.tint(.red)
                        .confirmationDialog("Revoke \(owner)'s \(key.surface) key?", isPresented: $revoking, titleVisibility: .visible) {
                            Button("Revoke", role: .destructive) { Task { await revoke() } }
                        } message: {
                            Text("Whatever holds it stops working now.")
                        }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}

/// A sheet with a form that hob may refuse: it stays up, and what was typed
/// with it, until the change is made or the person cancels.
struct ChangeSheet<Fields: View>: View {
    let title: String
    let action: String
    let ready: Bool
    let submit: () async throws -> Void
    @ViewBuilder let fields: Fields

    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var actionError: String?

    var body: some View {
        NavigationStack {
            Form { fields }
                .disabled(working)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(working) }
                    ToolbarItem(placement: .confirmationAction) {
                        if working { ProgressView() } else { Button(action) { Task { await go() } }.disabled(!ready) }
                    }
                }
                .failure("Not done", $actionError)
        }
        .interactiveDismissDisabled(working)
    }

    private func go() async {
        working = true
        defer { working = false }
        do {
            try await submit()
            dismiss()
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
    }
}

private struct NewPrincipalView: View {
    let kinds: [String]
    let realms: [String]
    let added: () async -> Void

    @Environment(Session.self) private var session
    @State private var new = NewPrincipal()

    var body: some View {
        ChangeSheet(title: "Add a principal", action: "Add", ready: !new.name.trimmingCharacters(in: .whitespaces).isEmpty) {
            try await session.withPasskey { [new] in _ = try await $0.add(principal: new) }
            await added()
        } fields: {
            Section {
                TextField("Name", text: $new.name).textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("Kind", selection: $new.kind) { ForEach(kinds, id: \.self) { Text($0).tag($0) } }
                Picker("Clearance, up to", selection: $new.maxClearance) { ForEach(realms, id: \.self) { Text($0).tag($0) } }
            } footer: {
                Text(new.kind == "agent" ? "An agent's keys only reach the sentinel and the mission queue. It is denied everything until it has a grant."
                     : new.kind == "human" ? "A person's keys can decide what the sentinel holds and manage every grant." : "")
            }
        }
    }
}

private struct MintKeyView: View {
    let principal: Principal
    let clearances: [String]
    let made: (MintedKey) async -> Void

    @Environment(Session.self) private var session
    @State private var new = NewKey()

    var body: some View {
        ChangeSheet(title: "New key for \(principal.name)", action: "Mint", ready: !new.surface.trimmingCharacters(in: .whitespaces).isEmpty) {
            let key = try await session.withPasskey { [new, principal] in try await $0.mint(for: principal.id, new) }
            Task { await made(key) }
        } fields: {
            Section {
                TextField("Surface, like phone", text: $new.surface).textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("Clearance", selection: $new.clearance) { ForEach(clearances, id: \.self) { Text($0).tag($0) } }
            } footer: {
                Text("The surface says where it will be used. Its other keys keep working.")
            }
        }
        .onAppear { if new.clearance.isEmpty { new.clearance = principal.maxClearance } }
    }
}

/// The raw token, this once.
private struct MintedKeyView: View {
    let minted: MintedKey

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // On one line: wrapped, it gains a hyphen that is not in it.
                    Text(minted.token).font(.system(.body, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.4).textSelection(.enabled).privacySensitive()
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        // Off the clipboard again before it is forgotten there.
                        UIPasteboard.general.setItems([["public.utf8-plain-text": minted.token]], options: [.expirationDate: Date.now.addingTimeInterval(600)])
                        copied = true
                    }
                } footer: {
                    Text("This is the only time it is shown. A copy leaves the clipboard after 10 minutes.")
                }
                Section {
                    LabeledContent("For", value: minted.principal)
                    LabeledContent("Surface", value: minted.surface)
                    LabeledContent("Clearance", value: minted.clearance)
                    if minted.rotated > 0 { LabeledContent("Older keys revoked", value: minted.rotated.formatted()) }
                }
            }
            .navigationTitle("New key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        // Not by a stray swipe: it cannot be shown again.
        .interactiveDismissDisabled()
    }
}
