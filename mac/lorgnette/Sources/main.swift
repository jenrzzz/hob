import Foundation

// Everything comes from the environment (bin/lorgnette writes it into the
// launchd agent), because the sandbox leaves no file worth reading:
//   LORGNETTE_BIND         addresses to listen on, comma-separated
//   LORGNETTE_PORT
//   LORGNETTE_KEY_SHA256   hex digest of the key; more than one, comma-separated
let environment = ProcessInfo.processInfo.environment

func list(_ name: String) -> [String] {
  (environment[name] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
}

func digest(_ hex: String) -> Data? {
  guard hex.count == 64 else { return nil }
  let digits = Array(hex)
  let bytes = stride(from: 0, to: 64, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
  return bytes.count == 32 ? Data(bytes) : nil
}

let digests = list("LORGNETTE_KEY_SHA256").compactMap(digest)
guard !digests.isEmpty, digests.count == list("LORGNETTE_KEY_SHA256").count else {
  log("LORGNETTE_KEY_SHA256 is not a SHA-256 digest; bin/lorgnette sets it")
  exit(78)
}
let hosts = list("LORGNETTE_BIND").isEmpty ? ["127.0.0.1"] : list("LORGNETTE_BIND")
guard let port = UInt16(environment["LORGNETTE_PORT"] ?? "8381"), port > 0 else {
  log("LORGNETTE_PORT is not a port")
  exit(78)
}

let reader = Reader()
let server = Server(reader: reader, digests: digests)
do {
  for host in hosts { try server.listen(host: host, port: port) }
} catch {
  log("cannot listen: \(error)")
  exit(69)
}

Task {
  let started = Date()
  do {
    try await reader.warm()
    log("ready after \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
  } catch {
    log("cannot load the text recognizer: \(error)")
    exit(70)
  }
}
dispatchMain()
