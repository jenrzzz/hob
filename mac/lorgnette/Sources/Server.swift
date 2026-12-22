import CryptoKit
import Foundation
import Network

/// As much HTTP/1.1 as one endpoint needs: one request to a connection, a
/// body of a declared length, a JSON answer, close. The key is checked
/// before any of the body is read.
final class Server: @unchecked Sendable {
  static let maxBody = 25 * 1024 * 1024
  static let maxHead = 16 * 1024
  static let maxConnections = 16
  static let receiveDeadline: TimeInterval = 30

  private let reader: Reader
  private let digests: [Data]
  private let queue = DispatchQueue(label: "lorgnette.http")
  private var listeners: [NWListener] = []
  private var open = 0  // on `queue`

  init(reader: Reader, digests: [Data]) {
    self.reader = reader
    self.digests = digests
  }

  func listen(host: String, port: UInt16) throws {
    let parameters = NWParameters.tcp
    parameters.allowLocalEndpointReuse = true
    parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)
    let listener = try NWListener(using: parameters)
    listener.stateUpdateHandler = { state in
      switch state {
      case .ready: log("listening on \(host) port \(port)")
      // Tailscale may not have its address yet at login; launchd tries again.
      case .failed(let error), .waiting(let error):
        log("cannot listen on \(host) port \(port): \(error)")
        exit(69)
      default: break
      }
    }
    listener.newConnectionHandler = { [weak self] in self?.accept($0) }
    listener.start(queue: queue)
    listeners.append(listener)
  }

  private func accept(_ connection: NWConnection) {
    guard open < Self.maxConnections else { return connection.cancel() }
    open += 1
    connection.stateUpdateHandler = { [weak self, weak connection] state in
      switch state {
      case .failed: connection?.cancel()
      case .cancelled:
        self?.open -= 1
        connection?.stateUpdateHandler = nil
      default: break
      }
    }
    connection.start(queue: queue)
    Task { await self.serve(connection) }
  }

  private func serve(_ connection: NWConnection) async {
    let slow = DispatchWorkItem { connection.cancel() }
    queue.asyncAfter(deadline: .now() + Self.receiveDeadline, execute: slow)
    let started = Date()
    do {
      let (status, answer) = try await respond(connection) { slow.cancel() }
      await send(connection, status, answer)
      connection.cancel()
      if answer["text"] != nil {
        // Never the words, only that there were some.
        log("read \(answer["pages_read"] ?? "?") of \(answer["pages"] ?? "?") pages in \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
      }
    } catch let refusal as Refusal {
      await send(connection, refusal.status, ["error": ["code": refusal.code, "message": refusal.message]])
      // Closing on a caller still sending can lose it the answer, so what
      // is left is read and dropped, for a moment.
      queue.asyncAfter(deadline: .now() + 2) { connection.cancel() }
      while let more = try? await receive(connection), !more.isEmpty {}
      connection.cancel()
    } catch {
      connection.cancel()
    }
    slow.cancel()
  }

  private func respond(_ connection: NWConnection, received: () -> Void) async throws -> (Int, [String: Any]) {
    var buffer = Data()
    let blank = Data("\r\n\r\n".utf8)
    var end = buffer.range(of: blank)
    while end == nil {
      guard buffer.count <= Self.maxHead else { throw Refusal(status: 431, code: "bad_request", message: "too many headers") }
      let more = try await receive(connection)
      guard !more.isEmpty else { throw CancellationError() }
      buffer.append(more)
      end = buffer.range(of: blank)
    }
    guard let request = Request(head: buffer[..<end!.lowerBound]) else {
      throw Refusal(status: 400, code: "bad_request", message: "not an HTTP request")
    }

    if request.method == "GET", request.path == "/health" {
      let ready = await reader.ready
      return (ready ? 200 : 503, ["ok": ready])
    }
    guard authorized(request.headers["authorization"]) else {
      throw Refusal(status: 401, code: "unauthorized", message: "send the key as Authorization: Bearer <key>")
    }
    guard request.path == "/v1/ocr" else { throw Refusal(status: 404, code: "not_found", message: "there is POST /v1/ocr and GET /health") }
    guard request.method == "POST" else { throw Refusal(status: 405, code: "bad_request", message: "POST the document") }
    let pages = try Self.pages(request.query["pages"])
    guard request.headers["transfer-encoding"] == nil, let length = request.headers["content-length"].flatMap({ Int($0) }), length > 0 else {
      throw Refusal(status: 411, code: "bad_request", message: "send the document as the body, with its Content-Length")
    }
    guard length <= Self.maxBody else { throw Refusal(status: 413, code: "too_large", message: "at most \(Self.maxBody) bytes") }
    if request.headers["expect"]?.lowercased() == "100-continue" { await write(connection, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)) }

    var body = Data(buffer[end!.upperBound...])
    while body.count < length {
      let more = try await receive(connection)
      guard !more.isEmpty else { throw CancellationError() }
      body.append(more)
    }
    received()

    let reading: Reading
    do {
      reading = try await reader.read(body.prefix(length), pages: pages)
    } catch let refusal as Refusal {
      throw refusal
    } catch {
      log("recognition failed: \(error)")
      throw Refusal(status: 500, code: "internal", message: "the text recognizer failed on this document")
    }
    return (200, [
      "kind": reading.kind, "pages": reading.pages, "pages_read": "\(reading.first)-\(reading.last)", "text": reading.text
    ])
  }

  static func pages(_ value: String?) throws -> ClosedRange<Int>? {
    guard let value, !value.isEmpty else { return nil }
    let ends = value.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
    guard (1...2).contains(ends.count), let first = ends[0], let last = ends[ends.count - 1], first >= 1, last >= first, last <= 1_000_000 else {
      throw Refusal(status: 400, code: "bad_request", message: "pages is a page number or a range like 1-5")
    }
    return first...last
  }

  private func authorized(_ header: String?) -> Bool {
    guard let header, header.lowercased().hasPrefix("bearer ") else { return false }
    let given = Data(SHA256.hash(data: Data(header.dropFirst(7).utf8)))
    // Digests of equal length, compared without stopping at a difference.
    return digests.reduce(false) { found, digest in zip(digest, given).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0 || found }
  }

  private func receive(_ connection: NWConnection) async throws -> Data {
    try await withCheckedThrowingContinuation { done in
      connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { data, _, _, error in
        if let data, !data.isEmpty { done.resume(returning: data) } else if let error { done.resume(throwing: error) } else { done.resume(returning: Data()) }
      }
    }
  }

  private func write(_ connection: NWConnection, _ data: Data) async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      connection.send(content: data, completion: .contentProcessed { _ in done.resume() })
    }
  }

  private func send(_ connection: NWConnection, _ status: Int, _ answer: [String: Any]) async {
    let body = (try? JSONSerialization.data(withJSONObject: answer, options: [.sortedKeys])) ?? Data("{}".utf8)
    let reason = HTTPURLResponse.localizedString(forStatusCode: status)
    let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    await write(connection, Data(head.utf8) + body)
  }
}

struct Request {
  let method: String
  let path: String
  var query: [String: String] = [:]
  var headers: [String: String] = [:]

  init?(head: Data) {
    guard let lines = String(data: head, encoding: .utf8)?.components(separatedBy: "\r\n") else { return nil }
    let words = lines[0].split(separator: " ")
    guard words.count == 3, words[2].hasPrefix("HTTP/1."), let target = URLComponents(string: String(words[1])) else { return nil }
    method = String(words[0])
    path = target.path
    for item in target.queryItems ?? [] { query[item.name] = item.value }
    for line in lines.dropFirst() {
      guard let colon = line.firstIndex(of: ":") else { return nil }
      headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
  }
}

func log(_ message: String) {
  FileHandle.standardError.write(Data("\(Date().formatted(.iso8601)) \(message)\n".utf8))
}
