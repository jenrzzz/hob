import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

/// What was shared, made into a mission: the images (shrunk, see
/// `SharedImage`), any text or link that came with them, who it is for, and
/// what they should do.
@MainActor
@Observable
final class ShareModel {
    static let maxImages = 5 // Mission::MAX_ATTACHMENTS

    let client: HobClient?
    private let providers: [NSItemProvider]

    var images: [SharedImage] = []
    var ask = ""
    var assignee = UserDefaults.standard.string(forKey: "lastAssignee") ?? ""
    var recentAssignees: [String] = []
    var preparing = true
    var sending = false
    var error: String?
    var queued: Mission?

    var done: () -> Void = {}
    var cancelled: () -> Void = {}

    init(providers: [NSItemProvider], client: HobClient?) {
        self.providers = providers
        self.client = client
    }

    var canSend: Bool {
        client != nil && !preparing && !sending && queued == nil
            && !trimmed(assignee).isEmpty && (!trimmed(ask).isEmpty || !images.isEmpty)
    }

    /// Read what was shared: images become JPEGs, text and links go in the ask.
    func load() async {
        Task { await loadRecentAssignees() }
        var extras: [String] = []
        var skipped = 0
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                guard images.count < Self.maxImages else { skipped += 1; continue }
                do {
                    images.append(try await SharedImage.load(from: provider))
                } catch {
                    self.error = "Could not read an image: \(error.localizedDescription)"
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                      let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) as? URL {
                extras.append(url.absoluteString)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) as? String {
                extras.append(text)
            }
        }
        if skipped > 0 { error = "hob takes \(Self.maxImages) images a mission; \(skipped) left out." }
        if !extras.isEmpty { ask = extras.joined(separator: "\n") }
        preparing = false
    }

    /// Agents the household has queued missions for lately, the last one
    /// used first. A suggestion only: any name can be typed.
    private func loadRecentAssignees() async {
        guard let client, let missions = try? await client.missions() else { return }
        var seen = Set<String>()
        var names = missions.map(\.assignee).filter { seen.insert($0).inserted }
        if let last = UserDefaults.standard.string(forKey: "lastAssignee"), let index = names.firstIndex(of: last) {
            names.insert(names.remove(at: index), at: 0)
        }
        recentAssignees = names
    }

    func send() async {
        guard let client, canSend else { return }
        sending = true
        error = nil
        defer { sending = false }
        let name = trimmed(assignee)
        let text = trimmed(ask)
        let draft = MissionDraft(
            assignee: name,
            title: Self.title(from: text, images: images.count),
            brief: text.isEmpty ? nil : text,
            attachments: images.map { ImageBlock(mediaType: "image/jpeg", data: $0.jpeg.base64EncodedString()) }
        )
        do {
            queued = try await client.createMission(draft)
            UserDefaults.standard.set(name, forKey: "lastAssignee")
            try? await Task.sleep(for: .seconds(1.2))
            done()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The mission's title: the ask's first line, or what was shared.
    static func title(from ask: String, images: Int) -> String {
        let first = ask.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if !first.isEmpty { return first.count > 80 ? String(first.prefix(79)) + "…" : first }
        return images == 1 ? "A photo from my phone" : "\(images) photos from my phone"
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
