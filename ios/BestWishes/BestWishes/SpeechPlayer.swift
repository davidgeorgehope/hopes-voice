import AVFoundation
import Foundation
import OSLog

/// Plays the server MP3. AVSpeech is a last-resort fallback only.
final class SpeechPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = SpeechPlayer()

    /// Taps start audio on `audioQueue` so a tap never waits on the audio system, so these three
    /// are read and written from both queues. `stateLock` guards them.
    private let stateLock = NSLock()
    private var _audioPlayer: AVAudioPlayer?
    private var _streamPlayer: AVPlayer?
    private var _playbackToken = UUID()
    private var audioPlayer: AVAudioPlayer? {
        get { stateLock.withLock { _audioPlayer } }
        set { stateLock.withLock { _audioPlayer = newValue } }
    }
    private var streamPlayer: AVPlayer? {
        get { stateLock.withLock { _streamPlayer } }
        set { stateLock.withLock { _streamPlayer = newValue } }
    }
    private var playbackToken: UUID {
        get { stateLock.withLock { _playbackToken } }
        set { stateLock.withLock { _playbackToken = newValue } }
    }
    private let audioQueue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.audio", qos: .userInitiated)
    private var endObserver: NSObjectProtocol?
    private let synthesizer = AVSpeechSynthesizer()
    private let sessionLock = NSLock()
    private var sessionReady = false

    /// Slugs of the last Speak request, in play order. Set before audio starts.
    private(set) var lastSpeakSequence: [String] = []
    /// Cached MP3 URLs requested for that sequence, same order.
    private(set) var lastSpeakAudioURLs: [URL] = []
    /// On-device voice used when spoken text differs from the cached MP3, or when there is no MP3.
    var voiceSettings: BoardImportVoice = .default
    /// 0...1 level for the current message. Never above the hearing cap. Default 1, same as today.
    private var _playbackVolume: Float = 1
    var playbackVolume: Float {
        get { stateLock.withLock { _playbackVolume } }
        set { stateLock.withLock { _playbackVolume = MessageVolumeLevel.clamped(newValue) } }
    }
    /// Lives for the whole app, so a synthesizer still talking never calls back into a freed player.
    private static let utteranceWaits = UtteranceWaits()

    override init() {
        super.init()
        synthesizer.delegate = Self.utteranceWaits
    }

    /// One step of a Speak: a card's recording, or text for the device voice.
    enum SpeechStep: Equatable {
        case recording(Card)
        case utterance(String)
    }

    /// Neighbouring text chips (typed words, phrases, reworded buttons) become one utterance,
    /// so a typed sentence sounds like a sentence instead of word, pause, word.
    /// With `deviceVoice`, every button is spoken by the device voice, so the whole bar
    /// becomes one natural sentence.
    static func speechPlan(_ cards: [Card], spokenTexts: [String]?, deviceVoice: Bool = false) -> [SpeechStep] {
        var steps: [SpeechStep] = []
        for (index, card) in cards.enumerated() {
            let custom = spokenTexts.flatMap { $0.indices.contains(index) ? customSpeech(for: card, spokenText: $0[index]) : nil }
            let spoken = custom ?? (deviceVoice ? card.word : nil)
            guard let spoken else {
                steps.append(.recording(card))
                continue
            }
            if case .utterance(let previous)? = steps.last {
                steps[steps.count - 1] = .utterance(previous + " " + spoken)
            } else {
                steps.append(.utterance(spoken))
            }
        }
        return steps
    }

    func speak(card: Card, spokenText: String? = nil, cache: AssetCache, api: APIClient) {
        prepareSession()
        stop()
        lastSpeakSequence = [card.slug]
        if cache.hasRecordedVoice(card.slug) {
            lastSpeakAudioURLs = [cache.recordedVoiceURL(for: card.slug)]
            SpeakTrace.log("speak recorded voice slug=\(card.slug) audio=\(cache.recordedVoiceURL(for: card.slug).path)")
            playNow(card: card, cache: cache, api: api)
            return
        }
        lastSpeakAudioURLs = [cache.audioURL(for: card.slug)]
        if let spoken = Self.customSpeech(for: card, spokenText: spokenText) {
            SpeakTrace.log("speak utterance slug=\(card.slug) word=\(card.word) text=\(spoken)")
            speakFallback(spoken)
            return
        }
        if voiceSettings.speaksButtonsWithDevice {
            SpeakTrace.log("speak device voice slug=\(card.slug) word=\(card.word)")
            speakFallback(card.word)
            return
        }
        SpeakTrace.log("speak slug=\(card.slug) word=\(card.word) audio=\(cache.audioURL(for: card.slug).path)")
        playNow(card: card, cache: cache, api: api)
    }

    /// Play each card's cached MP3 one after another. Does not concatenate a single phrase.
    /// When `spokenTexts` differs from the card word, that item uses AVSpeech instead of the MP3.
    func speakSequence(_ cards: [Card], spokenTexts: [String]? = nil, cache: AssetCache, api: APIClient) {
        prepareSession()
        stop()
        let token = playbackToken
        lastSpeakSequence = cards.map(\.slug)
        lastSpeakAudioURLs = cards.map { cache.hasRecordedVoice($0.slug) ? cache.recordedVoiceURL(for: $0.slug) : cache.audioURL(for: $0.slug) }
        SpeakTrace.log("speak-strip start count=\(cards.count) slugs=\(lastSpeakSequence.joined(separator: ","))")
        for (index, card) in cards.enumerated() {
            let audio = cache.audioURL(for: card.slug)
            SpeakTrace.log("speak-strip queue [\(index + 1)/\(cards.count)] slug=\(card.slug) word=\(card.word) audio=\(audio.path)")
        }
        let steps = Self.speechPlan(cards, spokenTexts: spokenTexts, deviceVoice: voiceSettings.speaksButtonsWithDevice)
        Task { @MainActor in
            for (index, step) in steps.enumerated() {
                guard playbackToken == token else { return }
                switch step {
                case .utterance(let text):
                    SpeakTrace.log("speak-strip utterance [\(index + 1)/\(steps.count)] text=\(text)")
                    // Wait for the voice to actually finish, so the next recording never talks over it.
                    await speakAndWait(text)
                case .recording(let card):
                    let audio = cache.audioURL(for: card.slug)
                    SpeakTrace.log("speak-strip play [\(index + 1)/\(steps.count)] slug=\(card.slug) word=\(card.word) audio=\(audio.path)")
                    await playAndWait(card: card, cache: cache, api: api, token: token)
                }
            }
            if playbackToken == token {
                SpeakTrace.log("speak-strip done")
            }
        }
    }

    /// Spoken text that should replace the cached MP3. Nil means play the recording.
    static func customSpeech(for card: Card, spokenText: String?) -> String? {
        guard let spoken = spokenText?.trimmingCharacters(in: .whitespacesAndNewlines), !spoken.isEmpty else {
            return nil
        }
        if spoken.caseInsensitiveCompare(card.word) == .orderedSame {
            return nil
        }
        return spoken
    }

    /// Say typed text with the device voice (keyboard page).
    func speakText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        prepareSession()
        stop()
        lastSpeakSequence = []
        lastSpeakAudioURLs = []
        SpeakTrace.log("speak typed text=\(trimmed)")
        speakFallback(trimmed)
    }

    func stop() {
        playbackToken = UUID()
        audioPlayer?.stop()
        audioPlayer = nil
        streamPlayer?.pause()
        streamPlayer = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        audioQueue.async { [synthesizer] in
            if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        }
        // A stopped sequence must not stay parked on its utterance.
        Self.utteranceWaits.finishAll()
    }

    private func playNow(card: Card, cache: AssetCache, api: APIClient) {
        if cache.hasRecordedVoice(card.slug) {
            playFile(cache.recordedVoiceURL(for: card.slug), slug: card.slug, word: card.word, label: "recorded voice")
            return
        }
        let local = cache.audioURL(for: card.slug)
        if cache.hasAudio(card.slug) {
            let token = playbackToken
            let word = card.word
            let slug = card.slug
            // Creating and starting the player can wait on the audio system (hundreds of ms
            // right after launch). Do it off the main thread; the visual tap feedback is instant.
            audioQueue.async { [self] in
                do {
                    let player = try AVAudioPlayer(contentsOf: local)
                    player.delegate = self
                    player.prepareToPlay()
                    guard playbackToken == token else { return } // a newer tap or Stop replaced this one
                    audioPlayer = player
                    startPlayer(player)
                    if playbackToken != token { player.stop() }
                    SpeakTrace.log("speak cached mp3 slug=\(slug) audio=\(local.path)")
                } catch {
                    SpeakTrace.log("local mp3 failed, not fetching remote: \(error)")
                    speakFallback(word)
                }
            }
            return
        }

        if let remote = api.absoluteURL(for: card.audioURL) {
            let item = AVPlayerItem(url: remote)
            let player = AVPlayer(playerItem: item)
            player.volume = MessageVolumeLevel.clamped(playbackVolume)
            player.play()
            streamPlayer = player
            SpeakTrace.log("speak remote stream slug=\(card.slug) url=\(remote.absoluteString)")
            return
        }

        speakFallback(card.word)
    }

    private func playAndWait(card: Card, cache: AssetCache, api: APIClient, token: UUID) async {
        if cache.hasRecordedVoice(card.slug) {
            await playFileAndWait(cache.recordedVoiceURL(for: card.slug), slug: card.slug, label: "recorded voice")
            return
        }
        let local = cache.audioURL(for: card.slug)
        if cache.hasAudio(card.slug) {
            do {
                let player = try AVAudioPlayer(contentsOf: local)
                player.delegate = self
                player.prepareToPlay()
                let duration = player.duration
                startPlayer(player)
                audioPlayer = player
                SpeakTrace.log("speak-strip cached mp3 slug=\(card.slug) audio=\(local.path)")
                let wait = duration > 0.05 ? duration : 0.3
                try? await Task.sleep(for: .seconds(wait))
                return
            } catch {
                SpeakTrace.log("local mp3 failed, not fetching remote: \(error)")
                speakFallback(card.word)
                try? await Task.sleep(for: .milliseconds(600))
                return
            }
        }

        if let remote = api.absoluteURL(for: card.audioURL) {
            let item = AVPlayerItem(url: remote)
            let player = AVPlayer(playerItem: item)
            let done = PlaybackDone()
            let observer = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { _ in done.flag = true }
            endObserver = observer
            streamPlayer = player
            player.volume = MessageVolumeLevel.clamped(playbackVolume)
            player.play()
            let deadline = Date().addingTimeInterval(6)
            while !done.flag && Date() < deadline && playbackToken == token {
                try? await Task.sleep(for: .milliseconds(50))
            }
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
            return
        }

        await speakAndWait(card.word)
    }

    /// Speak with the device voice and return when it finishes or is stopped. A long timeout
    /// guards against a synthesizer that never calls back.
    private func playFile(_ url: URL, slug: String, word: String, label: String) {
        let token = playbackToken
        audioQueue.async { [self] in
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = self
                player.prepareToPlay()
                guard playbackToken == token else { return }
                audioPlayer = player
                startPlayer(player)
                if playbackToken != token { player.stop() }
                SpeakTrace.log("speak \(label) slug=\(slug) audio=\(url.path)")
            } catch {
                SpeakTrace.log("\(label) failed, falling back: \(error)")
                speakFallback(word)
            }
        }
    }

    private func playFileAndWait(_ url: URL, slug: String, label: String) async {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            let duration = player.duration
            startPlayer(player)
            audioPlayer = player
            SpeakTrace.log("speak-strip \(label) slug=\(slug) audio=\(url.path)")
            let wait = duration > 0.05 ? duration : 0.3
            try? await Task.sleep(for: .seconds(wait))
        } catch {
            SpeakTrace.log("\(label) failed in strip: \(error)")
        }
    }

    private func speakAndWait(_ text: String) async {
        let settings = voiceSettings
        let waits = Self.utteranceWaits
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            // The utterance is made and spoken on the audio queue, like every other utterance.
            audioQueue.async { [synthesizer, audioQueue] in
                let utterance = Self.makeUtterance(text, settings: settings, volume: self.playbackVolume)
                waits.wait(for: utterance, done: done)
                synthesizer.speak(utterance)
                audioQueue.asyncAfter(deadline: .now() + 4.0 + Double(text.count) * 0.2) {
                    waits.finish(utterance)
                }
            }
        }
    }

    private func speakFallback(_ word: String) {
        let settings = voiceSettings
        let volume = playbackVolume
        audioQueue.async { [synthesizer] in
            synthesizer.speak(Self.makeUtterance(word, settings: settings, volume: volume))
        }
    }

    static func makeUtterance(_ word: String, settings: BoardImportVoice, volume: Float = 1) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: word)
        utterance.voice = AVSpeechSynthesisVoice(identifier: settings.voiceId) ?? AVSpeechSynthesisVoice(language: "en-US")
        let rate = max(0.1, min(settings.rate, 2.0))
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (0.92 * Float(rate))
        utterance.pitchMultiplier = Float(max(0.5, min(settings.pitch, 2.0))) * 1.05
        utterance.volume = MessageVolumeLevel.clamped(volume)
        return utterance
    }

    private func startPlayer(_ player: AVAudioPlayer) {
        player.volume = MessageVolumeLevel.clamped(playbackVolume)
        player.play()
    }

    /// Set up the audio session off the main thread. Called at launch, and again by any tap that
    /// finds the session not ready, so no tap ever waits for it: activating the session can take
    /// hundreds of milliseconds, and seconds on a simulator.
    func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            activateSession()
        }
    }

    /// Never blocks. If the session is ready this is a no-op; otherwise setup continues in the
    /// background and this tap plays with whatever session is current.
    private func prepareSession() {
        // A plain read: taking `sessionLock` here would wait for a setup that is in progress.
        if !sessionReady { warmUp() }
    }

    private func activateSession() {
        guard sessionLock.try() else { return } // another setup is already running
        defer { sessionLock.unlock() }
        guard !sessionReady else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            sessionReady = true
        } catch {
            SpeakTrace.log("audio session failed: \(error)")
        }
    }
}

private final class PlaybackDone: @unchecked Sendable {
    var flag = false
}

enum SpeakTrace {
    private static let logger = Logger(subsystem: "com.davidgeorgehope.hopesvoice", category: "speak")
    /// File appends happen here, never on the main thread: a tap must not wait on disk.
    private static let fileQueue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.speaktrace", qos: .utility)

    static func log(_ message: String) {
        let line = "Hope's Voice: \(message)"
        logger.info("\(message, privacy: .public)")
        fileQueue.async {
            print(line)
            fflush(stdout)
            guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            let url = dir.appendingPathComponent("speak.log")
            let data = Data((line + "\n").utf8)
            if FileManager.default.fileExists(atPath: url.path), let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}

/// Continuations waiting for an utterance to finish, keyed by the utterance. Each resumes once.
private final class UtteranceWaits: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]

    func wait(for utterance: AVSpeechUtterance, done: CheckedContinuation<Void, Never>) {
        lock.withLock { waits[ObjectIdentifier(utterance)] = done }
    }

    func finish(_ utterance: AVSpeechUtterance) {
        let done = lock.withLock { waits.removeValue(forKey: ObjectIdentifier(utterance)) }
        done?.resume()
    }

    func finishAll() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            defer { waits = [:] }
            return Array(waits.values)
        }
        all.forEach { $0.resume() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(utterance)
    }
}
