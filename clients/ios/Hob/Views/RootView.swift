import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session

    var body: some View {
        @Bindable var session = session
        if session.isConfigured {
            NavigationStack(path: $session.path) {
                InboxView()
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .petition(let id): PetitionView(id: id)
                        case .request(let id): RequestView(id: id)
                        case .ward: WardView()
                        case .wardRun(let id): WardRunView(id: id)
                        case .wardFinding(let id): WardFindingView(id: id)
                        case .wardThreat(let id): WardThreatView(id: id)
                        case .grants: GrantsView()
                        case .grant(let id): GrantView(id: id)
                        }
                    }
            }
            .task { session.navigationStackAppeared() }
            .onOpenURL { url in
                // hob://petition/<id>, request, ward-run, ward-finding, ward-threat, grant
                if url.scheme == "hob", let kind = url.host, let id = url.pathComponents.dropFirst().first,
                   let route = Route(kind: kind, id: id) {
                    session.open(route)
                }
            }
        } else {
            NavigationStack {
                SettingsView()
            }
        }
    }
}
