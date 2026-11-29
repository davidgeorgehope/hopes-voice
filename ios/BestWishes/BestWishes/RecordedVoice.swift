import AVFoundation
import Combine
import SwiftUI

/// A caregiver recording for one button, up to 30 seconds.
enum RecordedVoice {
    static let maxDuration: TimeInterval = 30

    /// A tiny valid WAV (0.1 s of silence) for tests and launch hooks. AVAudioPlayer plays it.
    static func silentWav(duration: TimeInterval = 0.1, sampleRate: Int = 8_000) -> Data {
        let samples = max(Int(duration * Double(sampleRate)), 1)
        var data = Data()
        func ascii(_ s: String) { data.append(contentsOf: s.utf8) }
        func le16(_ v: Int) {
            var x = UInt16(clamping: v)
            data.append(Data(bytes: &x, count: 2))
        }
        func le32(_ v: Int) {
            var x = UInt32(clamping: v)
            data.append(Data(bytes: &x, count: 4))
        }
        let dataSize = samples * 2
        ascii("RIFF")
        le32(36 + dataSize)
        ascii("WAVE")
        ascii("fmt ")
        le32(16)
        le16(1) // PCM
        le16(1) // mono
        le32(sampleRate)
        le32(sampleRate * 2)
        le16(2)
        le16(16)
        ascii("data")
        le32(dataSize)
        data.append(Data(count: dataSize))
        return data
    }
}

/// Press to record, play back, keep or redo. Used only in the button editor (caregiver).
@MainActor
final class VoiceRecorder: NSObject, ObservableObject, AVAudioPlayerDelegate, AVAudioRecorderDelegate {
    @Published var isRecording = false
    @Published var isPlaying = false
    @Published var elapsed: TimeInterval = 0
    @Published var previewURL: URL?
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var ticker: AnyCancellable?
    private var startedAt: Date?

    var hasPreview: Bool { previewURL != nil }

    func start() {
        stopPlayback()
        errorMessage = nil
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hopesvoice-record-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 22_050,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true)
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.prepareToRecord()
            guard recorder.record() else {
                errorMessage = "Could not start the recording."
                return
            }
            self.recorder = recorder
            previewURL = nil
            isRecording = true
            elapsed = 0
            startedAt = Date()
            ticker = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect().sink { [weak self] _ in
                self?.tick()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        recorder?.stop()
        if let url = recorder?.url, FileManager.default.fileExists(atPath: url.path) {
            previewURL = url
        }
        recorder = nil
        isRecording = false
        restorePlaybackSession()
    }

    func playPreview() {
        guard let url = previewURL else { return }
        stopPlayback()
        do {
            restorePlaybackSession()
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            player.play()
            self.player = player
            isPlaying = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
    }

    /// Load an already-saved recording so Play works when the editor opens.
    func loadPreview(_ data: Data) {
        guard !data.isEmpty else { return }
        let ext = data.starts(with: Data("RIFF".utf8)) ? "wav" : "m4a"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hopesvoice-preview-\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: url, options: .atomic)
            previewURL = url
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func discard() {
        stop()
        stopPlayback()
        if let url = previewURL { try? FileManager.default.removeItem(at: url) }
        previewURL = nil
        elapsed = 0
        errorMessage = nil
    }

    func previewData() -> Data? {
        guard let url = previewURL else { return nil }
        return try? Data(contentsOf: url)
    }

    private func tick() {
        guard isRecording, let startedAt else { return }
        elapsed = Date().timeIntervalSince(startedAt)
        if elapsed >= RecordedVoice.maxDuration {
            stop()
        }
    }

    private func restorePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in
            if !flag, self.errorMessage == nil {
                self.errorMessage = "The recording did not finish."
            }
        }
    }
}
