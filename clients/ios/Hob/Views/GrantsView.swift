import SwiftUI

/// What each agent may ask for, and what happens when it does.
struct GrantsView: View {
    @Environment(Session.self) private var session
    @State private var grants: [Grant] = []
    @State private var loaded = false
    @State private var loadError: String?
    @State private var search = ""

    var body: some View {
        List {
            if let loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            ForEach(sections, id: \.agent) { section in
                Section(section.agent.isEmpty ? "Every agent" : section.agent) {
                    ForEach(section.grants) { grant in
                        NavigationLink(value: Route.grant(grant.id)) { row(grant) }
                    }
                }
            }
        }
        .overlay {
            if sections.isEmpty && loadError == nil {
                if !loaded { ProgressView() } else if search.isEmpty { ContentUnavailableView("No grants", systemImage: "key") } else { ContentUnavailableView.search(text: search) }
            }
        }
        .navigationTitle("Grants")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Agent or capability")
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ grant: Grant) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(grant.capability).font(.system(.subheadline, design: .monospaced))
                Spacer()
                if let release = grant.release, let downTo = release.downTo, !downTo.isEmpty {
                    Label(downTo, systemImage: "arrow.down.to.line")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityLabel("Releases down to \(downTo)")
                }
                EffectBadge(effect: grant.effect)
            }
            if let guidance = grant.guidance, !guidance.isEmpty {
                Text(guidance).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }

    /// Agents by name, then the rules that cover all of them.
    private var sections: [(agent: String, grants: [Grant])] {
        let shown = grants.filter {
            search.isEmpty || $0.capability.localizedCaseInsensitiveContains(search) || ($0.agent ?? "every agent").localizedCaseInsensitiveContains(search)
        }
        return Dictionary(grouping: shown) { $0.agent ?? "" }
            .map { (agent: $0.key, grants: $0.value.sorted { $0.capability < $1.capability }) }
            .sorted { ($0.agent.isEmpty ? 1 : 0, $0.agent) < ($1.agent.isEmpty ? 1 : 0, $1.agent) }
    }

    private func load() async {
        do {
            grants = try await session.grants()
            loadError = nil
            loaded = true
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

struct EffectBadge: View {
    let effect: String

    var body: some View {
        Text(effect)
            .font(.caption.weight(.semibold))
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch effect {
        case "allow": return .green
        case "review": return .blue
        case "confirm": return .orange
        case "deny": return .red
        default: return .secondary
        }
    }
}
