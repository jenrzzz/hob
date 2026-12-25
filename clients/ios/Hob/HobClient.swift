import Foundation

/// hob's HTTP API with a person's key: the sentinel's petitions and requests,
/// and this phone's registration. Errors carry hob's own `error` message.
struct HobClient: Sendable {
    let baseURL: URL
    let key: String

    struct Failure: LocalizedError {
        let status: Int
        let message: String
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

    func dashboard() async throws -> Dashboard {
        try await get("/v1/dashboard")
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
        var request = build(path)
        request.timeoutInterval = timeout
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Self.encoder.encode(body)
        return try await send(request)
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

    private struct ErrorBody: Decodable { var error: String? }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        // Some replies are wrapped in hob's own error shape with a 2xx (a refused completion); not ours.
        try Self.decoder.decode(T.self, from: try await data(for: request))
    }

    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // Not [String: String]: an error body may carry other fields (ping's `sent: false`).
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            throw Failure(status: status, message: message ?? "hob answered HTTP \(status)")
        }
        return data
    }
}
