import SwiftUI

/// What the household's agents keep, and what was taken away.
struct RecordsView: View {
    @Environment(Session.self) private var session
    @State private var index: RecordsIndex?
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            if let index {
                Section {
                    ForEach(index.collections) { collection in
                        NavigationLink(value: Route.collection(collection.name)) { row(collection) }
                    }
                }
                if !index.retracted.isEmpty {
                    Section {
                        ForEach(index.retracted) { RetractedRow(record: $0) { await load() } }
                    } header: {
                        Text("Retracted records")
                    } footer: {
                        Text("No agent can read these. Restore one, or purge it for good.")
                    }
                }
            }
        }
        .overlay {
            if let index, index.collections.isEmpty {
                ContentUnavailableView("No collections yet", systemImage: "archivebox")
            } else if index == nil && loadError == nil {
                ProgressView()
            }
        }
        .navigationTitle("Records")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ collection: RecordCollection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(collection.name)
                Spacer()
                if collection.retractedAt != nil { WardBadge(text: "retracted", color: .orange) }
                Text(collection.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
            }
            Text([collection.realm, collection.lastWriteAt.map { "written \($0.formatted(.relative(presentation: .named)))" } ?? "never written"].joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        do {
            index = try await session.reading { try await $0.records() }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// One collection: what it holds, its latest records, and, once retracted,
/// the way back or out.
struct CollectionView: View {
    let name: String

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var collection: RecordCollection?
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var working = false
    @State private var purging = false
    @State private var typedName = ""

    var body: some View {
        Group {
            if let collection {
                form(collection)
            } else if let loadError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: name) { await load() }
        .refreshable { await load() }
        .failure("Not done", $actionError)
        .alert("Purge \(name)?", isPresented: $purging) {
            TextField(name, text: $typedName).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) { typedName = "" }
            Button("Purge for good", role: .destructive) { Task { await purge() } }
        } message: {
            Text("Every record in it and every version of them goes, and cannot come back. Type its name to go on.")
        }
    }

    private func form(_ collection: RecordCollection) -> some View {
        Form {
            if let at = collection.retractedAt {
                Section {
                    Label("Retracted \(at.formatted(.relative(presentation: .named)))\(collection.retractedBy.map { " by \($0)" } ?? "")", systemImage: "archivebox")
                    Button("Restore") { Task { await restore() } }
                    Button("Purge for good…", role: .destructive) { purging = true }
                } footer: {
                    Text("No agent can read or write it.")
                }
                .disabled(working)
            }
            Section {
                Field("Holds", collection.description)
                Field("Realm", collection.realm)
                Field("Owner", collection.owner + (collection.proposedBy.map { ", asked for by \($0)" } ?? ""))
                Field("Key", collection.key)
                Field("Records", collection.count.formatted())
                if let schema = collection.schema, !schema.isEmpty {
                    DisclosureGroup("Schema, version \(collection.schemaVersion)") { JSONBlock("Schema", schema) }
                } else {
                    Field("Schema", "None")
                }
            }
            if let records = collection.records {
                Section("Latest records") {
                    if records.isEmpty { Text("None").foregroundStyle(.secondary) }
                    ForEach(records) { record in
                        DisclosureGroup {
                            if let links = record.links, !links.isEmpty { Field("Links", links.joined(separator: "\n")) }
                            JSONBlock("Data", record.data)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.key).font(.system(.subheadline, design: .monospaced))
                                Text(["v\(record.version)", record.writtenBy + (record.surface.map { " via \($0)" } ?? ""),
                                      record.updatedAt.formatted(.relative(presentation: .named))].joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if let retracted = collection.retracted, !retracted.isEmpty {
                Section("Retracted") {
                    ForEach(retracted) { RetractedRow(record: $0) { await load() } }
                }
            }
        }
    }

    private func load() async {
        do {
            collection = try await session.reading { [name] in try await $0.collection(name) }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func restore() async {
        working = true
        defer { working = false }
        do {
            collection = try await session.reading { [name] in try await $0.restore(collection: name) }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func purge() async {
        working = true
        defer { working = false; typedName = "" }
        do {
            try await session.withPasskey { [name, typedName] in try await $0.purge(collection: name, confirming: typedName) }
            dismiss()
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
    }
}

/// A record taken away: who, why, and the two things to do about it.
private struct RetractedRow: View {
    let record: RetractedRecord
    let changed: () async -> Void

    @Environment(Session.self) private var session
    @State private var purging = false
    @State private var working = false
    @State private var actionError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(record.ref).font(.system(.subheadline, design: .monospaced)).textSelection(.enabled)
            Text([record.retractedAt.formatted(.relative(presentation: .named)), record.by.map { "by \($0)" }, record.reason].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Restore") { Task { await act { try await session.reading { [record] in _ = try await $0.restore(record: record.id) } } } }
                Button("Purge", role: .destructive) { purging = true }.tint(.red)
                if working { ProgressView() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(working)
        }
        .confirmationDialog("Purge \(record.ref)?", isPresented: $purging, titleVisibility: .visible) {
            Button("Purge for good", role: .destructive) {
                Task { await act { try await session.withPasskey { [record] in try await $0.purge(record: record.id) } } }
            }
        } message: {
            Text("It and every version of it goes, and cannot come back.")
        }
        .failure("Not done", $actionError)
    }

    private func act(_ work: () async throws -> Void) async {
        working = true
        defer { working = false }
        do {
            try await work()
            await changed()
        } catch is CancellationError {
        } catch {
            actionError = error.localizedDescription
        }
    }
}

extension View {
    /// An alert that says why something did not happen.
    func failure(_ title: String, _ message: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
