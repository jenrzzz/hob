import SwiftUI

/// The household's e-ink displays: what each may show, which grants can
/// release onto it from above, and who can see it. The last is what the
/// release reviewer is told about it.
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
                DisplaySection(display: display) { saved in
                    if let at = displays.firstIndex(where: { $0.id == saved.id }) { displays[at] = saved }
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
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await load() }
        .task { await load() }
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

private struct DisplaySection: View {
    let display: HouseDisplay
    let saved: (HouseDisplay) -> Void

    @Environment(Session.self) private var session
    @State private var audience = ""
    @State private var saving = false
    @State private var saveError: String?

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(display.name).font(.headline)
                Spacer()
                Text(display.realm).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Field("Kind", ([display.model] + display.roles + (display.status == "active" ? [] : [display.status])).joined(separator: " · "))
            TextField("Who can see it", text: $audience, axis: .vertical)
                .lineLimit(1...5)
                .accessibilityLabel("Who can see \(display.name)")
            if edited {
                Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(saving)
            }
            if let saveError { Text(saveError).font(.footnote).foregroundStyle(.red) }
            ForEach(display.releasedToBy ?? [], id: \.self) { reach in
                NavigationLink(value: Route.grant(reach.grant)) {
                    Label("\(reach.agent) · \(reach.capability)", systemImage: "arrow.down.to.line").font(.footnote)
                }
            }
        } footer: {
            Text((display.releasedToBy ?? []).isEmpty
                 ? "No grant releases onto it from a higher realm."
                 : "These grants can release onto it from a higher realm. Whoever reads what they send is told who can see it.")
        }
        .onAppear { audience = display.audience ?? "" }
        .onChange(of: display) { audience = display.audience ?? "" }
    }

    private var edited: Bool {
        audience.trimmingCharacters(in: .whitespacesAndNewlines) != (display.audience ?? "")
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            saved(try await session.update(display: display.id, audience: audience.trimmingCharacters(in: .whitespacesAndNewlines)))
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}
