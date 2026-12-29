import SwiftUI

/// Everything ever asked of the sentinel, newest first, a page at a time as
/// it scrolls, filtered by hob rather than among what is loaded.
struct HistoryView: View {
    @Environment(Session.self) private var session

    @State private var filter = HistoryFilter()
    @State private var rows: [HistoryPage.Row] = []
    @State private var page: HistoryPage?
    @State private var loadingMore = false
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Section {
                    Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Button("Try again") { Task { if rows.isEmpty { await load() } else { await more() } } }
                }
            }
            if let page {
                Section("Filter") {
                    Picker("Kind", selection: $filter.kind) {
                        Text("Requests and petitions").tag("")
                        Text("Requests").tag("requests")
                        Text("Petitions").tag("petitions")
                        Text("Releases").tag("releases")
                    }
                    picker("Agent", "All agents", $filter.agent, page.agents)
                    picker("Capability", "All capabilities", $filter.capability, page.capabilities)
                    picker("Status", "All statuses", $filter.status, page.statuses)
                }
            }
            Section {
                ForEach(rows) { row in
                    NavigationLink(value: row.kind == "petition" ? Route.petition(row.id) : Route.request(row.id)) { HistoryRow(row: row) }
                }
                if page?.next != nil, loadError == nil {
                    ProgressView().frame(maxWidth: .infinity)
                        .onAppear { Task { await more() } }
                        .id(rows.count)
                }
            }
        }
        .overlay {
            if page == nil && loadError == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom) {
            if page != nil && rows.isEmpty { Text("Nothing matches").foregroundStyle(.secondary).padding() }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: filter) { await load() }
    }

    private func picker(_ title: String, _ all: String, _ selection: Binding<String>, _ values: [String]) -> some View {
        Picker(title, selection: selection) {
            Text(all).tag("")
            ForEach(values, id: \.self) { Text($0).tag($0) }
        }
    }

    private func load() async {
        do {
            let first = try await session.history(filter)
            guard !Task.isCancelled else { return }
            page = first
            rows = first.items
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func more() async {
        guard !loadingMore, let next = page?.next else { return }
        loadingMore = true
        defer { loadingMore = false }
        let asked = filter
        do {
            let following = try await session.history(asked, before: next)
            // A filter changed, or a refresh, while this was on its way.
            guard asked == filter, page?.next == next else { return }
            page = following
            rows += following.items
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

private struct HistoryRow: View {
    let row: HistoryPage.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Text(row.agent).fontWeight(.semibold)) \(Text(row.kind == "petition" ? "petitioned" : "asked for \(row.capability ?? "")").foregroundStyle(.secondary))")
                    .font(.subheadline)
                Spacer()
                StatusBadge(status: row.status)
            }
            if let about = row.about, !about.isEmpty { Text(about).lineLimit(2) }
            if let release = row.release {
                Label(release.recalled ? "\(release.crossing), recalled" : release.crossing, systemImage: "arrow.down.to.line")
                    .font(.caption).foregroundStyle(release.recalled ? Color.red : Color.secondary)
            }
            Text([row.createdAt.formatted(.relative(presentation: .named)), row.decidedBy.map { "by \($0)" }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
