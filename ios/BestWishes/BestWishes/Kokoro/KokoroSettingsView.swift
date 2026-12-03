import Combine
import AVFoundation
import SwiftUI

/// Downloads the Kokoro model after a caregiver asks for it, with progress.
@MainActor
final class KokoroDownloader: NSObject, ObservableObject, URLSessionDownloadDelegate {
    enum State: Equatable {
        case idle
        case downloading(Double)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    var onInstalled: (() -> Void)?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?

    func start() {
        guard task == nil else { return }
        state = .downloading(0)
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        self.session = session
        let task = session.downloadTask(with: KokoroModelStore.downloadURL)
        self.task = task
        task.resume()
    }

    func cancel() {
        task?.cancel()
        finish(.idle)
    }

    private func finish(_ next: State) {
        task = nil
        session?.invalidateAndCancel()
        session = nil
        state = next
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : KokoroModelStore.expectedBytes
        let fraction = min(1, Double(totalBytesWritten) / Double(total))
        Task { @MainActor in
            if case .downloading = self.state { self.state = .downloading(fraction) }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The system deletes `location` when this returns, so keep a copy before checking it.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("kokoro-\(UUID().uuidString).onnx")
        do {
            try FileManager.default.moveItem(at: location, to: kept)
        } catch {
            Task { @MainActor in self.finish(.failed("Could not save the download.")) }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try KokoroModelStore.install(downloadedFile: kept)
                Task { @MainActor in
                    self.finish(.idle)
                    self.onInstalled?()
                }
            } catch {
                Task { @MainActor in self.finish(.failed("The voice file did not download correctly. Try again.")) }
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, (error as NSError).code != NSURLErrorCancelled else { return }
        Task { @MainActor in self.finish(.failed("No connection. Connect to Wi-Fi and try again.")) }
    }
}

/// Settings rows under the voice picker: Kokoro status, download, and removal.
struct KokoroSettingsRows: View {
    var onInstalled: () -> Void
    @StateObject private var downloader = KokoroDownloader()
    @State private var availability = KokoroSupport.currentAvailability

    var body: some View {
        Group {
            switch availability {
            case .lowMemory:
                Text("Kokoro neural voices are not available on this device. They need about 4 GB of memory.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("settingsKokoroUnavailable")
            case .modelNotInstalled:
                switch downloader.state {
                case .downloading(let fraction):
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: fraction)
                        Text("Downloading Kokoro voices… \(Int(fraction * 100))%").font(.footnote)
                        Button("Cancel", role: .cancel) { downloader.cancel() }
                    }
                default:
                    Button {
                        downloader.onInstalled = { availability = KokoroSupport.currentAvailability; onInstalled() }
                        downloader.start()
                    } label: {
                        Label("Download Kokoro voices (92 MB)", systemImage: "arrow.down.circle")
                    }
                    .accessibilityIdentifier("settingsKokoroDownload")
                    if case .failed(let message) = downloader.state {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                    Text("Natural-sounding voices that run on this device. One download over Wi-Fi, then they work offline. Picking one makes buttons speak with it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            case .available:
                Text("Kokoro voices are installed and listed above. They run on this device, offline.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Remove Kokoro voices", role: .destructive) {
                    KokoroModelStore.remove()
                    availability = KokoroSupport.currentAvailability
                    onInstalled()
                }
                .accessibilityIdentifier("settingsKokoroRemove")
            }
        }
    }
}

/// The Try it button for a Kokoro voice. Waits for the real Kokoro sound (up to 3 s) instead of
/// quietly playing the Apple voice, so what you hear is what you picked.
@MainActor
final class KokoroTry {
    static let shared = KokoroTry()
    private var player: AVAudioPlayer?

    func play(_ text: String, voice: BoardImportVoice, fallback: @escaping () -> Void) {
        player?.stop()
        guard KokoroRuntime.isSelected(voice), let service = KokoroRuntime.service else { fallback(); return }
        service.clip(for: text, voice: KokoroRuntime.voiceKey(for: voice), speed: KokoroRuntime.speed(for: voice), deadline: 3) { url, _ in
            Task { @MainActor in
                guard let url, let player = try? AVAudioPlayer(contentsOf: url) else { fallback(); return }
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                try? AVAudioSession.sharedInstance().setActive(true)
                self.player = player
                player.play()
            }
        }
    }
}
