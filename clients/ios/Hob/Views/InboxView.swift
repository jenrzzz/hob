import SwiftUI

/// What the sentinel is holding for a person, then what it decided lately.
struct InboxView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false

    var body: some View {
        List {
            if let error = session.loadError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
            Section("Needs you") {
                if session.needsPerson.isEmpty {
                    ContentUnavailableView(
                        session.loading && session.lastRefresh == nil ? "Loading" : "Nothing waiting",
                        systemImage: "checkmark.seal",
                        description: Text("Petitions and requests that need a person land here, and on the lock screen.")
                    )
                } else {
                    ForEach(session.needsPerson) { item in
                        NavigationLink(value: item.route) { InboxRow(item: item) }
                    }
                }
            }
            if let ward = session.ward {
                Section("Ward") {
                    NavigationLink(value: Route.ward) { WardRow(ward: ward) }
                }
            }
            Section {
                NavigationLink(value: Route.grants) { Label("Grants", systemImage: "key") }
            }
            if !session.recent.isEmpty {
                Section("Recent") {
                    ForEach(session.recent) { item in
                        NavigationLink(value: item.route) { InboxRow(item: item) }
                    }
                }
            }
        }
        .navigationTitle("Hob")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink { HistoryView() } label: { Image(systemName: "clock.arrow.circlepath") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack { SettingsView() }
        }
        .refreshable { await session.refresh() }
        .task { await session.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await session.refresh() } }
        }
    }
}

/// The ward in a line: how much is open, and what it last said.
struct WardRow: View {
    let ward: WardStatus

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                if let headline = ward.triage?.headline, ward.openCount > 0 {
                    Text(headline).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        } icon: {
            Image(systemName: ward.openCount > 0 || stale ? "exclamationmark.shield" : "checkmark.shield")
                .foregroundStyle(ward.openCount > 0 || stale ? .orange : .green)
        }
    }

    private var stale: Bool { ward.checks.contains { $0.enabled && $0.stale } }

    private var title: String {
        switch ward.openCount {
        case 0: return stale ? "A check is overdue" : "Nothing open"
        case 1: return "1 open finding"
        default: return "\(ward.openCount) open findings"
        }
    }
}

struct InboxRow: View {
    let item: InboxItem
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // At the largest sizes the badge gets a line of its own.
            let top = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            top {
                // One text, so a long capability wraps as a sentence does.
                Text("\(Text(agent).fontWeight(.semibold)) \(Text(kind).foregroundStyle(.secondary))")
                    .font(.subheadline)
                if !typeSize.isAccessibilitySize { Spacer() }
                StatusBadge(status: status)
            }
            Text(headline).font(.body).lineLimit(3)
            Text(item.createdAt, format: .relative(presentation: .named))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var agent: String {
        switch item {
        case .petition(let row): return row.agent
        case .request(let row): return row.agent
        }
    }

    private var kind: String {
        switch item {
        case .petition: return "petitions"
        case .request(let row): return "asks for \(row.capability)"
        }
    }

    private var status: String {
        switch item {
        case .petition(let row): return row.status
        case .request(let row): return row.status
        }
    }

    private var headline: String {
        switch item {
        case .petition(let row): return row.want
        case .request(let row): return row.reason ?? row.arguments.flatMap { $0.isEmpty ? nil : $0.summary } ?? "No reason given"
        }
    }
}
