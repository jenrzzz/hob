import AuthenticationServices
import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        @Bindable var session = session
        if session.isConfigured {
            TabView(selection: $session.tab) {
                stack(.inbox) { InboxView() }
                    .badge(session.needsPerson.count)
                    .tabItem { Label("Inbox", systemImage: "tray") }
                stack(.overview) { OverviewView() }
                    .tabItem { Label("Overview", systemImage: "house") }
                stack(.ward) { WardView() }
                    .tabItem { Label("Ward", systemImage: "shield") }
                stack(.more) { MoreView() }
                    .tabItem { Label("More", systemImage: "ellipsis") }
            }
            .task {
                // Ephemeral: no cookie of an earlier sign-in to answer for the person.
                session.browse = { url in
                    try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: SignIn.callbackScheme, preferredBrowserSession: .ephemeral)
                }
            }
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

    /// A tab's own navigation, reaching every screen.
    private func stack(_ tab: Tab, @ViewBuilder root: () -> some View) -> some View {
        NavigationStack(path: Binding(get: { session.paths[tab] ?? [] }, set: { session.paths[tab] = $0 })) {
            root().navigationDestination(for: Route.self) { destination($0) }
        }
        .task { session.stackAppeared(tab) }
        .tag(tab)
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        // Deciding takes the whole screen: its bar sits where the tabs are.
        case .petition(let id): PetitionView(id: id).toolbar(.hidden, for: .tabBar)
        case .request(let id): RequestView(id: id).toolbar(.hidden, for: .tabBar)
        case .ward: WardView()
        case .wardRun(let id): WardRunView(id: id)
        case .wardFinding(let id): WardFindingView(id: id)
        case .wardThreat(let id): WardThreatView(id: id)
        case .grants: GrantsView()
        case .grant(let id): GrantView(id: id)
        case .displays: DisplaysView()
        case .display(let id): DisplayView(id: id)
        case .displayBoards: DisplayBoardsView()
        case .displayBoard(let name, let display): DisplayBoardView(name: name, display: display)
        case .history: HistoryView()
        case .people: PeopleView()
        case .contacts: ContactsView()
        case .loop(let loop): LoopView(loop: loop)
        case .person(let id): PersonView(id: id)
        case .records: RecordsView()
        case .health: HealthView()
        case .location: LocationView()
        case .daybook: DaybookView()
        case .collection(let name): CollectionView(name: name)
        case .principals: PrincipalsView()
        case .principal(let id): PrincipalView(id: id)
        case .goferKeys: GoferKeysView()
        case .heraldKeys: HeraldKeysView()
        case .usage(let query): UsageView(query: query)
        case .usageCall(let id): UsageCallView(id: id)
        case .forge: ForgeView()
        case .forgeMission(let id): ForgeMissionView(id: id)
        case .forgeSession(let mission, let item): ForgeSessionView(mission: mission, item: item)
        case .settings: SettingsView()
        }
    }
}
