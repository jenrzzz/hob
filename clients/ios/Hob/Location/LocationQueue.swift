import Foundation

/// Fixes hob has not taken yet, one to a line in a file of the app's own: a
/// tunnel, a dead spot, or iOS ending the app loses none of them. Readable
/// once the phone has been unlocked since it started, and left out of backups.
struct LocationQueue {
    /// Weeks of moving about. Past it, the oldest go.
    static let most = 50_000

    private(set) var fixes: [LocationFix]
    private let file: URL

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appending(path: "location-queue.jsonl")
        let decoder = JSONDecoder()
        fixes = ((try? Data(contentsOf: file)) ?? Data()).split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(LocationFix.self, from: $0) }
    }

    mutating func append(_ fix: LocationFix) {
        fixes.append(fix)
        guard fixes.count <= Self.most else {
            fixes.removeFirst(fixes.count - Self.most)
            return rewrite()
        }
        guard let line = Self.line(fix) else { return }
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            rewrite()
        }
    }

    /// The oldest `count`, now that hob has them.
    mutating func removeFirst(_ count: Int) {
        fixes.removeFirst(min(count, fixes.count))
        rewrite()
    }

    mutating func clear() {
        fixes = []
        try? FileManager.default.removeItem(at: file)
    }

    private func rewrite() {
        let data = fixes.compactMap(Self.line).reduce(into: Data()) { $0.append($1) }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private static func line(_ fix: LocationFix) -> Data? {
        guard var data = try? JSONEncoder().encode(fix) else { return nil }
        data.append(UInt8(ascii: "\n"))
        return data
    }
}
