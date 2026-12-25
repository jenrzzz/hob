import AVFoundation
import SwiftUI

/// What a request would do, as sections of a form: facts, text, files.
struct DecisionContextSections: View {
    let requestID: String
    let context: DecisionContext

    var body: some View {
        Section("What it would do") {
            if let warning = context.warning {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            ForEach(context.facts, id: \.self) { Field($0.label, $0.value) }
            ForEach(context.blocks, id: \.self) { block in
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.label).font(.caption).foregroundStyle(.secondary)
                    Text(block.text)
                        .font(block.code ? .system(.footnote, design: .monospaced) : .body)
                        .textSelection(.enabled)
                }
            }
        }
        if !context.files.isEmpty {
            Section(context.files.count == 1 ? "File" : "\(context.files.count) files") {
                ForEach(context.files) { ContextFileView(requestID: requestID, file: $0) }
            }
        }
    }
}

private struct ContextFileView: View {
    let requestID: String
    let file: DecisionContext.File

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch file.preview {
            case "image": ContextImage(requestID: requestID, file: file)
            case "audio": ContextAudio(requestID: requestID, file: file)
            default: EmptyView()
            }
            Text(file.name).textSelection(.enabled)
            if !file.facts.isEmpty { Text(file.facts).font(.caption).foregroundStyle(.secondary) }
            if let excerpt = file.excerpt {
                Text(excerpt).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            }
            if let note = file.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            if let sha = file.sha256 {
                Text("SHA-256 \(sha)").font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }
}

/// The photo an agent would send, large enough to judge.
private struct ContextImage: View {
    let requestID: String
    let file: DecisionContext.File

    @Environment(Session.self) private var session
    @State private var image: UIImage?
    @State private var error: String?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Preview of \(file.name)")
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard image == nil else { return }
        do {
            let data = try await session.requestMedia(requestID, index: file.index)
            image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: Self.fit(data))
            error = image == nil ? "This file is not an image the phone can show." : nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    /// The image's own shape, no larger than a screen needs.
    private static func fit(_ data: Data) -> CGSize {
        guard let size = UIImage(data: data)?.size, size.width > 0, size.height > 0 else { return CGSize(width: 1, height: 1) }
        let scale = min(1, 1600 / max(size.width, size.height))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// A segment to listen to before it goes in a show.
private struct ContextAudio: View {
    let requestID: String
    let file: DecisionContext.File

    @Environment(Session.self) private var session
    @State private var player = AudioClip()

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Task { await player.toggle { try await session.requestMedia(requestID, index: file.index) } }
            } label: {
                if player.loading {
                    ProgressView()
                } else {
                    Label(player.playing ? "Pause" : "Play", systemImage: player.playing ? "pause.fill" : "play.fill")
                }
            }
            .buttonStyle(.bordered)
            .disabled(player.loading)
            if let error = player.error { Text(error).font(.footnote).foregroundStyle(.orange) }
        }
        .onDisappear { player.stop() }
    }
}

@MainActor
@Observable
private final class AudioClip: NSObject, AVAudioPlayerDelegate {
    var playing = false
    var loading = false
    var error: String?
    @ObservationIgnored private var player: AVAudioPlayer?

    func toggle(_ fetch: () async throws -> Data) async {
        if playing {
            player?.pause()
            playing = false
            return
        }
        do {
            if player == nil {
                loading = true
                defer { loading = false }
                let made = try AVAudioPlayer(data: try await fetch())
                made.delegate = self
                player = made
            }
            // Heard with the ringer off: the person asked for it.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            playing = player?.play() ?? false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func stop() {
        guard player != nil else { return }
        player?.stop()
        playing = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playing = false }
    }
}
