import AuthenticationServices
import SwiftUI
import UIKit

/// The app's state: the connection to hob, the inbox, navigation, and this
/// phone's push registration. One instance, on the main actor.
@MainActor
@Observable
final class Session {
    static let shared = Session()

    private(set) var client: HobClient? = Config.client()
    var isConfigured: Bool { client != nil }

    var petitions: [Petition] = []
    var requests: [SentinelRequest] = []
    var ward: WardStatus?
    var loading = false
    var loadError: String?
    var lastRefresh: Date?

    var tab = Tab.inbox
    /// Each tab's navigation stack; a tapped notification replaces the one
    /// for its tab with its item.
    var paths: [Tab: [Route]] = [:]

    /// The tabs whose `NavigationStack` has appeared. A route opened before
    /// then — a cold launch from a notification, or a tab not visited yet —
    /// is held in `pendingRoute` instead of touching `paths`, which can crash
    /// pushing into a stack that SwiftUI has not yet attached to the view
    /// hierarchy.
    private var readyTabs = Set<Tab>()
    private var pendingRoute: Route?

    // Push
    var deviceToken: String?
    var registeredDevice: DeviceRecord?
    var pushError: String?

    private init() {}

    // MARK: Connection

    /// Verify the key (GET /v1/devices needs a person's key) and keep it.
    func connect(serverURL: String, key: String) async throws {
        let url = try Self.server(serverURL)
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = HobClient(baseURL: url, key: trimmedKey)
        _ = try await candidate.devices()
        await adopt(candidate)
    }

    /// Sign in through hob in a browser sheet (SignIn): `authenticate` shows
    /// the sheet and returns the hob://signed-in URL it ended on.
    func signIn(serverURL: String, authenticate: (URL) async throws -> URL) async throws {
        let url = try Self.server(serverURL)
        let request = SignIn(server: url, device: UIDevice.current.name)
        let code = try request.code(from: try await authenticate(request.url))
        let session = try await HobClient(baseURL: url, key: "").appSession(code: code, verifier: request.verifier)
        await adopt(HobClient(baseURL: url, key: session.key))
    }

    /// Shows a page in a browser sheet that keeps nothing, and returns the
    /// hob:// URL it ended on. RootView supplies it.
    @ObservationIgnored var browse: ((URL) async throws -> URL)?

    func reading<T>(_ work: (HobClient) async throws -> T) async throws -> T {
        try await work(try connected())
    }

    /// Something hob wants a fresh passkey for: tried, and when hob says so,
    /// tried again once the person has used it. Throws CancellationError when
    /// they close the sheet.
    func withPasskey<T>(_ work: (HobClient) async throws -> T) async throws -> T {
        let client = try connected()
        do {
            return try await work(client)
        } catch let failure as HobClient.Failure where failure.needsPasskey {
            guard let browse else { throw failure }
            let request = SignIn(server: client.baseURL, device: UIDevice.current.name, elevating: true)
            let callback: URL
            do {
                callback = try await browse(request.url)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                throw CancellationError()
            }
            try await client.elevate(code: try request.code(from: callback), verifier: request.verifier)
            return try await work(client)
        }
    }

    private func adopt(_ candidate: HobClient) async {
        // A trail is for the hob it was begun for, whoever signs in to another.
        if let client, client.baseURL != candidate.baseURL {
            LocationTracker.shared.stop()
            DaybookSync.shared.stop()
        }
        Config.serverURL = candidate.baseURL.absoluteString
        Config.apiKey = candidate.key
        client = candidate
        registeredDevice = nil
        await registerDevice()
        await refresh()
    }

    private static func server(_ text: String) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed), url.host != nil else {
            throw HobClient.Failure(status: 0, message: "That is not a URL.")
        }
        return url
    }

    func disconnect() {
        HealthSync.shared.stop()
        LocationTracker.shared.stop()
        DaybookSync.shared.stop()
        Config.apiKey = nil
        client = nil
        petitions = []
        requests = []
        ward = nil
        registeredDevice = nil
        tab = .inbox
        paths = [:]
        readyTabs = []
        pendingRoute = nil
    }

    // MARK: Inbox

    func refresh() async {
        guard let client else { return }
        loading = true
        defer { loading = false }
        async let ward: Void = refreshWard()
        do {
            async let petitions = client.petitions()
            async let requests = client.requests()
            self.petitions = try await petitions
            self.requests = try await requests
            loadError = nil
            lastRefresh = Date()
        } catch {
            loadError = error.localizedDescription
        }
        await ward
    }

    /// A page of everything ever asked, for the History screen — kept apart
    /// from `petitions`/`requests`, which are the live inbox.
    func history(_ filter: HistoryFilter, before: String? = nil) async throws -> HistoryPage {
        try await connected().history(filter, before: before)
    }

    func requestMedia(_ id: String, index: Int) async throws -> Data {
        try await connected().requestMedia(id, index: index)
    }

    // MARK: Grants

    /// What each agent holds, and the rules that cover every agent.
    func grants() async throws -> [Grant] {
        try await connected().grants()
    }

    func grant(_ id: Int) async throws -> Grant {
        try await connected().grant(id)
    }

    func update(grant id: Int, _ change: GrantChange) async throws -> Grant {
        try await connected().update(grant: id, change)
    }

    // MARK: Releases

    func displays() async throws -> [HouseDisplay] {
        try await connected().displays()
    }

    func update(display id: String, audience: String) async throws -> HouseDisplay {
        try await connected().update(display: id, audience: audience)
    }

    func update(display id: String, settings: DisplaySettings) async throws -> HouseDisplay {
        try await connected().update(display: id, settings: settings)
    }

    func display(_ id: String) async throws -> HouseDisplay {
        try await connected().display(id)
    }

    func displayFrame(_ id: String, board: String? = nil) async throws -> Data {
        try await connected().displayFrame(id, board: board)
    }

    func update(display id: String, rotation: [HouseDisplay.Slot]) async throws -> HouseDisplay {
        try await connected().update(display: id, rotation: rotation)
    }

    /// A board joins the end of a display's rotation, as it stands on hob now.
    func add(board: String, toRotationOf id: String, seconds: Int = 300) async throws -> HouseDisplay {
        let client = try connected()
        let rotation = try await client.display(id).rotation ?? []
        return try await client.update(display: id, rotation: rotation + [HouseDisplay.Slot(board: board, seconds: seconds)])
    }

    func next(display id: String) async throws -> HouseDisplay {
        try await connected().next(display: id)
    }

    func show(board: String, on id: String, ttl: Int) async throws -> HouseDisplay {
        try await connected().show(board: board, on: id, ttl: ttl)
    }

    func clear(post: String, on id: String) async throws -> HouseDisplay {
        try await connected().clear(post: post, on: id)
    }

    func displayBoards() async throws -> [DisplayBoard] {
        try await connected().displayBoards()
    }

    func displayBoard(_ name: String) async throws -> DisplayBoard {
        try await connected().displayBoard(name)
    }

    func delete(displayBoard name: String) async throws {
        try await connected().delete(displayBoard: name)
    }

    /// A released request should not have gone out: what it put up comes
    /// down, and its grant's releases wait for a person.
    func recall(request id: String, rationale: String?) async throws -> SentinelRequest {
        let row = try await connected().recall(request: id, ReleaseRecall(rationale: rationale))
        store(row)
        return row
    }

    // MARK: Deciding

    /// Petitions and requests a person has to look at, newest first.
    var needsPerson: [InboxItem] {
        (petitions.filter(\.needsPerson).map(InboxItem.petition) + requests.filter(\.needsPerson).map(InboxItem.request))
            .sorted { $0.createdAt > $1.createdAt }
    }

    var recent: [InboxItem] {
        (petitions.filter { !$0.needsPerson }.map(InboxItem.petition) + requests.filter { !$0.needsPerson }.map(InboxItem.request))
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(40)
            .map { $0 }
    }

    /// A tap on a notification or a `hob://` link: not signed in is a no-op
    /// (there is no inbox to open into), and before the stack exists yet the
    /// route waits for `stackAppeared(_:)`.
    func open(_ route: Route) {
        guard isConfigured else { return }
        tab = route.tab
        guard readyTabs.contains(route.tab) else {
            pendingRoute = route
            return
        }
        pendingRoute = nil
        paths[route.tab] = [route]
        Task { await refresh() }
    }

    /// A tab's `NavigationStack` has appeared: open whatever route was
    /// brought along for it before it existed.
    func stackAppeared(_ tab: Tab) {
        readyTabs.insert(tab)
        if let route = pendingRoute, route.tab == tab { open(route) }
    }

    /// A tab, at its first screen.
    func show(_ tab: Tab) {
        if readyTabs.contains(tab) { paths[tab] = [] }
        self.tab = tab
    }

    func dashboard() async throws -> Dashboard {
        try await connected().dashboard()
    }

    func petition(_ id: String) async throws -> Petition {
        guard let client else { throw HobClient.Failure(status: 0, message: "Not connected.") }
        let row = try await client.petition(id)
        store(row)
        return row
    }

    func request(_ id: String) async throws -> SentinelRequest {
        guard let client else { throw HobClient.Failure(status: 0, message: "Not connected.") }
        let row = try await client.request(id)
        store(row)
        return row
    }

    func decide(petition id: String, _ decision: PetitionDecision) async throws -> Petition {
        guard let client else { throw HobClient.Failure(status: 0, message: "Not connected.") }
        let row = try await client.decide(petition: id, decision)
        store(row)
        return row
    }

    func decide(request id: String, _ decision: RequestDecision) async throws -> SentinelRequest {
        guard let client else { throw HobClient.Failure(status: 0, message: "Not connected.") }
        let row = try await client.decide(request: id, decision)
        store(row)
        return row
    }

    private func store(_ row: Petition) {
        if let index = petitions.firstIndex(where: { $0.id == row.id }) { petitions[index] = row } else { petitions.insert(row, at: 0) }
    }

    private func store(_ row: SentinelRequest) {
        if let index = requests.firstIndex(where: { $0.id == row.id }) { requests[index] = row } else { requests.insert(row, at: 0) }
    }

    // MARK: Ward

    /// The ward's row in the inbox. Kept as it was when the ward cannot be
    /// read: the inbox is about petitions and requests first.
    func refreshWard() async {
        guard let client, let status = try? await client.wardStatus() else { return }
        ward = status
    }

    func wardFindings(state: String) async throws -> [WardFinding] {
        try await connected().wardFindings(state: state)
    }

    func wardFinding(_ id: String) async throws -> WardFinding {
        try await connected().wardFinding(id)
    }

    func wardRun(_ id: String) async throws -> WardRun {
        try await connected().wardRun(id)
    }

    func wardThreat(_ id: String) async throws -> WardThreat {
        try await connected().wardThreat(id)
    }

    func acknowledge(_ findings: [WardFinding], note: String, until: Date?) async throws {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try await connected().acknowledge(WardAcknowledgement(
            ids: findings.map(\.id), note: trimmed.isEmpty ? nil : trimmed, until: until.map { ISO8601DateFormatter().string(from: $0) }
        ))
        await refreshWard()
    }

    func unacknowledge(_ id: String) async throws {
        _ = try await connected().unacknowledge(id)
        await refreshWard()
    }

    func runWardCheck(_ slug: String) async throws -> WardCheckRun {
        try await connected().runWardCheck(slug)
    }

    func decide(threat id: String, proposal: String, _ decision: String) async throws -> WardThreat {
        try await connected().decide(threat: id, proposal: proposal, decision)
    }

    private func connected() throws -> HobClient {
        guard let client else { throw HobClient.Failure(status: 0, message: "Not connected.") }
        return client
    }

    // MARK: Push

    /// Apple issued a token (every launch, once authorized): tell hob.
    func deviceTokenArrived(_ token: String) async {
        deviceToken = token
        pushError = nil
        await registerDevice()
    }

    func enableNotifications() async {
        pushError = nil
        if await !PushCenter.shared.enable() {
            pushError = "Notifications are off for Hob. Turn them on in Settings."
        }
    }

    func registerDevice() async {
        guard let client, let deviceToken else { return }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        do {
            registeredDevice = try await client.register(DeviceRegistration(
                token: deviceToken, environment: PushEnvironment.current, name: UIDevice.current.name, appVersion: version
            ))
        } catch {
            pushError = "Could not register this phone with hob: \(error.localizedDescription)"
        }
    }

    /// A test notification through hob and Apple. Returns what to tell the person.
    func sendTestPush() async -> String {
        guard let client, let deviceToken else { return "No device token yet. Enable notifications first." }
        do {
            let result = try await client.ping(token: deviceToken)
            return result.sent ? "Sent. It should arrive in a moment." : (result.error ?? "hob could not send it.")
        } catch {
            return error.localizedDescription
        }
    }
}

/// A row in the inbox: either kind, with what the list needs from both.
enum InboxItem: Identifiable, Hashable {
    case petition(Petition)
    case request(SentinelRequest)

    var id: String {
        switch self {
        case .petition(let row): return "petition/\(row.id)"
        case .request(let row): return "request/\(row.id)"
        }
    }

    var route: Route {
        switch self {
        case .petition(let row): return .petition(row.id)
        case .request(let row): return .request(row.id)
        }
    }

    var createdAt: Date {
        switch self {
        case .petition(let row): return row.createdAt
        case .request(let row): return row.createdAt
        }
    }
}
