import Foundation

/// hob's HTTP API with a person's key: the sentinel's petitions and requests,
/// and this phone's registration. Errors carry hob's own `error` message.
struct HobClient: Sendable {
    let baseURL: URL
    let key: String

    struct Failure: LocalizedError {
        let status: Int
        let message: String
        /// hob's own word for it, when the HTTP status is not enough.
        var code: String?
        /// The key alone is not enough for this (V1::ElevationsController).
        var needsPasskey: Bool { code == "elevation_required" }
        var errorDescription: String? { message }
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = fractional.date(from: text) ?? plain.date(from: text) { return date }
            throw DecodingError.dataCorruptedError(in: try decoder.singleValueContainer(), debugDescription: "not a date: \(text)")
        }
        return decoder
    }()

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }()

    // MARK: Sentinel

    func petitions() async throws -> [Petition] {
        try await get("/v1/sentinel/petitions")
    }

    func petition(_ id: String) async throws -> Petition {
        try await get("/v1/sentinel/petitions/\(id)")
    }

    func decide(petition id: String, _ decision: PetitionDecision) async throws -> Petition {
        try await post("/v1/sentinel/petitions/\(id)/decide", body: decision)
    }

    func requests() async throws -> [SentinelRequest] {
        try await get("/v1/sentinel/requests")
    }

    func request(_ id: String) async throws -> SentinelRequest {
        try await get("/v1/sentinel/requests/\(id)")
    }

    func decide(request id: String, _ decision: RequestDecision) async throws -> SentinelRequest {
        try await post("/v1/sentinel/requests/\(id)/decide", body: decision)
    }

    /// One file a request's context lists, for the ones a phone draws or plays.
    func requestMedia(_ id: String, index: Int) async throws -> Data {
        var request = build("/v1/sentinel/requests/\(id)/media/\(index)")
        request.timeoutInterval = 120
        return try await data(for: request)
    }

    func history(_ filter: HistoryFilter, before: String?) async throws -> HistoryPage {
        try await get("/v1/sentinel/history", query: filter.query + (before.map { [URLQueryItem(name: "before", value: $0)] } ?? []))
    }

    func grants() async throws -> [Grant] {
        try await get("/v1/sentinel/policies")
    }

    func grant(_ id: Int) async throws -> Grant {
        try await get("/v1/sentinel/policies/\(id)")
    }

    func update(grant id: Int, _ change: GrantChange) async throws -> Grant {
        try await post("/v1/sentinel/policies/\(id)/revise", body: change)
    }

    func recall(request id: String, _ recall: ReleaseRecall) async throws -> SentinelRequest {
        try await post("/v1/sentinel/requests/\(id)/recall", body: recall)
    }

    func displays() async throws -> [HouseDisplay] {
        try await get("/v1/displays")
    }

    func update(display id: String, audience: String) async throws -> HouseDisplay {
        try await patch("/v1/displays/\(id)", body: DisplayAudience(audience: audience))
    }

    func update(display id: String, settings: DisplaySettings) async throws -> HouseDisplay {
        try await patch("/v1/displays/\(id)", body: settings)
    }

    func display(_ id: String) async throws -> HouseDisplay {
        try await get("/v1/displays/\(id)")
    }

    /// What a display shows now, or one of its boards as it would draw it: a PNG, upright.
    /// hob may have to draw it first, so it is given time.
    func displayFrame(_ id: String, board: String?) async throws -> Data {
        var request = build("/v1/displays/\(id)/frame", query: board.map { [URLQueryItem(name: "board", value: $0)] } ?? [])
        request.timeoutInterval = 60
        return try await data(for: request)
    }

    func update(display id: String, rotation: [HouseDisplay.Slot]) async throws -> HouseDisplay {
        try await send(posting("/v1/displays/\(id)/rotation", DisplayRotation(rotation: rotation), timeout: 30, method: "PUT"))
    }

    func next(display id: String) async throws -> HouseDisplay {
        try await post("/v1/displays/\(id)/next", body: Empty())
    }

    func show(board: String, on id: String, ttl: Int) async throws -> HouseDisplay {
        try await post("/v1/displays/\(id)/show", body: DisplayShow(board: board, ttl: ttl))
    }

    func clear(post: String, on id: String) async throws -> HouseDisplay {
        var request = build("/v1/displays/\(id)/posts/\(post)")
        request.httpMethod = "DELETE"
        return try await send(request)
    }

    func displayBoards() async throws -> [DisplayBoard] {
        try await get("/v1/display_boards")
    }

    func displayBoard(_ name: String) async throws -> DisplayBoard {
        try await get("/v1/display_boards/\(name)")
    }

    func delete(displayBoard name: String) async throws {
        var request = build("/v1/display_boards/\(name)")
        request.httpMethod = "DELETE"
        let _: DisplayBoardDeleted = try await send(request)
    }

    func dashboard() async throws -> Dashboard {
        try await get("/v1/dashboard")
    }

    // MARK: People and records

    func people(search: String) async throws -> PeopleList {
        try await get("/v1/people", query: search.isEmpty ? [] : [URLQueryItem(name: "q", value: search)])
    }

    func peopleLoops() async throws -> PeopleLoops {
        try await get("/v1/people/loops")
    }

    func person(_ id: String) async throws -> PersonBrief {
        try await get("/v1/people/\(id)")
    }

    func revise(loop id: String, _ change: LoopChange) async throws {
        var request = try posting("/v1/people/loops/\(id)", change, timeout: 30)
        request.httpMethod = "PATCH"
        _ = try await data(for: request)
    }

    func settle(loop id: String, _ settling: LoopSettling) async throws {
        try await send("/v1/people/loops/\(id)/settle", body: settling)
    }

    func dismiss(loop id: String, _ dismissal: LoopDismissal) async throws {
        try await send("/v1/people/loops/\(id)/dismiss", body: dismissal)
    }

    func importContacts(_ contacts: ContactImport) async throws -> ContactReceipt {
        try await post("/v1/people/import", body: contacts, timeout: 120)
    }

    func records() async throws -> RecordsIndex {
        try await get("/v1/records")
    }

    func collection(_ name: String) async throws -> RecordCollection {
        try await get("/v1/records/\(name)")
    }

    func restore(collection name: String) async throws -> RecordCollection {
        try await post("/v1/records/\(name)/restore", body: Empty())
    }

    func purge(collection name: String, confirming typed: String) async throws {
        try await send("/v1/records/\(name)/purge", body: ["confirm_name": typed])
    }

    func restore(record id: String) async throws -> KeptRecord {
        try await post("/v1/records/r/\(id)/restore", body: Empty())
    }

    func purge(record id: String) async throws {
        try await send("/v1/records/r/\(id)/purge", body: Empty())
    }

    // MARK: Principals and keys

    func principals() async throws -> PrincipalList {
        try await get("/v1/principals")
    }

    func add(principal: NewPrincipal) async throws -> Principal {
        try await post("/v1/principals", body: principal)
    }

    func unfreeze(principal id: Int) async throws -> Principal {
        try await post("/v1/principals/\(id)/unfreeze", body: Empty())
    }

    func delete(principal id: Int) async throws {
        try await send("/v1/principals/\(id)/delete", body: Empty())
    }

    func mint(for principal: Int, _ key: NewKey) async throws -> MintedKey {
        try await post("/v1/principals/\(principal)/keys", body: key)
    }

    func rotate(key id: Int) async throws -> MintedKey {
        try await post("/v1/keys/\(id)/rotate", body: Empty())
    }

    func revoke(key id: Int) async throws {
        try await send("/v1/keys/\(id)/revoke", body: Empty())
    }

    func goferKeys() async throws -> GoferKeys {
        try await get("/v1/gofer_keys")
    }

    func goferKey(of browser: String) async throws -> GoferKey {
        try await get("/v1/gofer_keys/current", query: [URLQueryItem(name: "browser", value: browser)])
    }

    func update(gofer edit: GoferKeyEdit) async throws -> KeyChange {
        try await post("/v1/gofer_keys", body: edit)
    }

    func heraldKeys() async throws -> HeraldKeys {
        try await get("/v1/herald_keys")
    }

    func heraldKeys(on herald: String) async throws -> [HeraldKey] {
        let list: HeraldKeyList = try await get("/v1/herald_keys/\(herald)")
        return list.keys
    }

    func update(herald edit: HeraldKeyEdit) async throws -> KeyChange {
        try await post("/v1/herald_keys", body: edit)
    }

    // MARK: Usage and the forge

    func usageReport(_ query: UsageQuery) async throws -> UsageReport {
        try await get("/v1/usage/report", query: query.items)
    }

    func usageCalls(_ query: UsageQuery, before: String?) async throws -> UsageCalls {
        try await get("/v1/usage/calls", query: query.items + (before.map { [URLQueryItem(name: "before", value: $0)] } ?? []))
    }

    func usageCall(_ id: String) async throws -> UsageCallDetail {
        try await get("/v1/usage/calls/\(id)")
    }

    func forge(kind: String, status: String, before: String?) async throws -> ForgeList {
        let items = [URLQueryItem(name: "kind", value: kind), URLQueryItem(name: "status", value: status), URLQueryItem(name: "before", value: before)]
        return try await get("/v1/forge", query: items.filter { !($0.value ?? "").isEmpty })
    }

    func forgeMission(_ id: String) async throws -> ForgeMissionDetail {
        try await get("/v1/forge/\(id)")
    }

    func forgeSteps(mission: String, session: String, from: Int) async throws -> ForgeSteps {
        try await get("/v1/forge/\(mission)/sessions/\(session)", query: [URLQueryItem(name: "from", value: String(from))])
    }

    func forgeSessionFile(mission: String, session: String) async throws -> Data {
        var request = build("/v1/forge/\(mission)/sessions/\(session)/raw")
        request.timeoutInterval = 120
        return try await data(for: request)
    }

    // MARK: Ward

    func wardStatus() async throws -> WardStatus {
        try await get("/v1/ward/status")
    }

    func wardFindings(state: String) async throws -> [WardFinding] {
        try await get("/v1/ward/findings", query: [URLQueryItem(name: "state", value: state)])
    }

    func wardFinding(_ id: String) async throws -> WardFinding {
        try await get("/v1/ward/findings/\(id)")
    }

    func wardRun(_ id: String) async throws -> WardRun {
        try await get("/v1/ward/runs/\(id)")
    }

    func acknowledge(_ acknowledgement: WardAcknowledgement) async throws -> [WardFinding] {
        try await post("/v1/ward/findings/ack", body: acknowledgement)
    }

    func unacknowledge(_ id: String) async throws -> WardFinding {
        try await post("/v1/ward/findings/\(id)/unack", body: Empty())
    }

    func runWardCheck(_ slug: String) async throws -> WardCheckRun {
        try await post("/v1/ward/checks/\(slug)/run", body: Empty())
    }

    func wardThreat(_ id: String) async throws -> WardThreat {
        try await get("/v1/ward/threats/\(id)")
    }

    func decide(threat id: String, proposal: String, _ decision: String) async throws -> WardThreat {
        try await post("/v1/ward/threats/\(id)/proposals/\(proposal)/\(decision)", body: WardDecision())
    }

    // MARK: Metrics

    /// Every metric in sight, retired ones too.
    func metrics() async throws -> MetricList {
        try await get("/v1/metrics", query: [URLQueryItem(name: "retired", value: "true")])
    }

    @discardableResult
    func define(_ metric: MetricDefinition) async throws -> MetricDefined {
        try await post("/v1/metrics", body: metric)
    }

    func report(_ report: MetricReport) async throws -> MetricReceipt {
        try await post("/v1/metrics/points", body: report)
    }

    func record(_ reading: MetricReading) async throws -> MetricReceipt {
        try await post("/v1/metrics/points", body: reading)
    }

    // MARK: Todos

    func capture(_ todo: TodoDraft) async throws -> Todo {
        try await post("/v1/todos", body: todo)
    }

    // MARK: Location

    func locations(from: Date, to: Date) async throws -> LocationTrail {
        try await get("/v1/locations", query: Self.span(from, to))
    }

    func report(_ report: LocationReport) async throws -> LocationReceipt {
        try await post("/v1/locations", body: report)
    }

    /// All of them, without times. Needs a fresh passkey.
    func deleteLocations(from: Date?, to: Date?) async throws -> LocationsDeleted {
        var request = build("/v1/locations", query: Self.span(from, to))
        request.httpMethod = "DELETE"
        return try await send(request)
    }

    private static func span(_ from: Date?, _ to: Date?) -> [URLQueryItem] {
        [("from", from), ("to", to)].compactMap { name, date in
            date.map { URLQueryItem(name: name, value: ISO8601DateFormatter().string(from: $0)) }
        }
    }

    // MARK: Daybook

    func daybook(from: Date, to: Date) async throws -> Daybook {
        try await get("/v1/daybook", query: Self.span(from, to))
    }

    func set(_ settings: DaybookSettings) async throws -> DaybookSettings {
        try await patch("/v1/daybook", body: settings)
    }

    func report(_ report: DaybookReport) async throws -> DaybookReceipt {
        try await post("/v1/daybook/spans", body: report)
    }

    func change(place id: String, _ change: DaybookPlaceChange) async throws -> DaybookPlace {
        try await patch("/v1/daybook/places/\(id)", body: change)
    }

    func correct(entry id: String, _ correction: DaybookCorrection) async throws {
        _ = try await data(for: posting("/v1/daybook/entries/\(id)", correction, timeout: 30, method: "PATCH"))
    }

    func remove(entry id: String) async throws -> DaybookRemoved {
        var request = build("/v1/daybook/entries/\(id)")
        request.httpMethod = "DELETE"
        return try await send(request)
    }

    func computerCode() async throws -> ComputerCode {
        try await post("/v1/computers", body: Empty())
    }

    func remove(computer id: Int) async throws -> ComputerRemoved {
        var request = build("/v1/computers/\(id)")
        request.httpMethod = "DELETE"
        return try await send(request)
    }

    /// All of it. Needs a fresh passkey.
    func deleteDaybook() async throws -> DaybookDeleted {
        var request = build("/v1/daybook")
        request.httpMethod = "DELETE"
        return try await send(request)
    }

    func say(_ report: AvailabilityReport) async throws {
        try await send("/v1/situation", body: report)
    }

    func end(_ ending: SituationEnding) async throws {
        try await send("/v1/situation/end", body: ending)
    }

    // MARK: Missions

    /// The newest hundred missions this key can see: the share sheet's
    /// recent assignees.
    func missions() async throws -> [Mission] {
        try await get("/v1/missions")
    }

    /// Queue work for an agent, images and all (the share sheet).
    func createMission(_ draft: MissionDraft) async throws -> Mission {
        try await post("/v1/missions", body: draft, timeout: 120)
    }

    // MARK: Signing in

    /// Trade the one-time code from the browser sign-in for a key. Needs no
    /// key of its own (the client's is ignored).
    func appSession(code: String, verifier: String) async throws -> AppSession {
        try await post("/v1/app_sessions", body: AppSessionRequest(code: code, codeVerifier: verifier))
    }

    /// Raise this client's key for a few minutes with a code from a fresh passkey.
    func elevate(code: String, verifier: String) async throws {
        try await send("/v1/elevation", body: AppSessionRequest(code: code, codeVerifier: verifier))
    }

    // MARK: Devices

    func devices() async throws -> [DeviceRecord] {
        try await get("/v1/devices")
    }

    func register(_ device: DeviceRegistration) async throws -> DeviceRecord {
        try await post("/v1/devices", body: device)
    }

    func ping(token: String) async throws -> PingResult {
        try await post("/v1/devices/\(token)/ping", body: Empty())
    }

    // MARK: HTTP

    private struct Empty: Encodable {}

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await send(build(path, query: query))
    }

    private func post<T: Decodable, B: Encodable>(_ path: String, body: B, timeout: TimeInterval = 30) async throws -> T {
        try await send(posting(path, body, timeout: timeout))
    }

    private func patch<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await send(posting(path, body, timeout: 30, method: "PATCH"))
    }

    /// A POST whose answer has nothing in it to read.
    private func send<B: Encodable>(_ path: String, body: B) async throws {
        _ = try await data(for: posting(path, body, timeout: 30))
    }

    private func posting<B: Encodable>(_ path: String, _ body: B, timeout: TimeInterval, method: String = "POST") throws -> URLRequest {
        var request = build(path)
        request.timeoutInterval = timeout
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Self.encoder.encode(body)
        return request
    }

    private func build(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        return request
    }

    private struct ErrorBody: Decodable { var error: String?; var status: String? }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        // Some replies are wrapped in hob's own error shape with a 2xx (a refused completion); not ours.
        try Self.decoder.decode(T.self, from: try await data(for: request))
    }

    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // Not [String: String]: an error body may carry other fields (ping's `sent: false`).
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw Failure(status: status, message: body?.error ?? "hob answered HTTP \(status)", code: body?.status)
        }
        return data
    }
}
