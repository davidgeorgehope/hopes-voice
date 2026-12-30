import AVFoundation
import Foundation
import OSLog
import UIKit

/// Plays the server MP3. AVSpeech is a last-resort fallback only.
/// Not main-actor bound: taps call in on the main thread and players start on `audioQueue`,
/// so every piece of shared state below sits behind `stateLock`.
nonisolated final class SpeechPlayer: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    static let shared = SpeechPlayer()

    /// Taps start audio on `audioQueue` so a tap never waits on the audio system, so these three
    /// are read and written from both queues. `stateLock` guards them.
    private let stateLock = NSLock()
    private var _audioPlayer: AVAudioPlayer?
    private var _streamPlayer: AVPlayer?
    private var _playbackToken = UUID()
    /// Replacing or clearing the current player retires the old one instead of freeing it (#189).
    private var audioPlayer: AVAudioPlayer? {
        get { stateLock.withLock { _audioPlayer } }
        set {
            let old = stateLock.withLock { () -> AVAudioPlayer? in
                defer { _audioPlayer = newValue }
                return _audioPlayer
            }
            if let old, old !== newValue { PlayerRetirement.retire(old) }
        }
    }
    private var streamPlayer: AVPlayer? {
        get { stateLock.withLock { _streamPlayer } }
        set { stateLock.withLock { _streamPlayer = newValue } }
    }
    private var playbackToken: UUID {
        get { stateLock.withLock { _playbackToken } }
        set { stateLock.withLock { _playbackToken = newValue } }
    }
    /// Internal test hook: whether an active AVAudioPlayer is currently installed.
    var hasActiveAudioPlayer: Bool { audioPlayer != nil }
    /// Pure token gate shared with unit tests (#154).
    static func shouldStartStep(token: UUID, currentToken: UUID) -> Bool {
        token == currentToken
    }
    private let audioQueue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.audio", qos: .userInitiated)
    private var _endObserver: NSObjectProtocol?
    private var endObserver: NSObjectProtocol? {
        get { stateLock.withLock { _endObserver } }
        set { stateLock.withLock { _endObserver = newValue } }
    }
    private let synthesizer = AVSpeechSynthesizer()
    private let sessionLock = NSLock()
    private var sessionReady = false

    /// Slugs of the last Speak request, in play order. Set before audio starts.
    private var _lastSpeakSequence: [String] = []
    private(set) var lastSpeakSequence: [String] {
        get { stateLock.withLock { _lastSpeakSequence } }
        set { stateLock.withLock { _lastSpeakSequence = newValue } }
    }
    /// Cached MP3 URLs requested for that sequence, same order.
    private var _lastSpeakAudioURLs: [URL] = []
    private(set) var lastSpeakAudioURLs: [URL] {
        get { stateLock.withLock { _lastSpeakAudioURLs } }
        set { stateLock.withLock { _lastSpeakAudioURLs = newValue } }
    }
    /// How the last tap or Speak actually produced sound. Set before playback starts.
    enum SpeechRoute: Equatable {
        case recorded
        case cachedFile
        case remoteStream
        case deviceUtterance
    }
    private var _lastSpeechRoute: SpeechRoute?
    private(set) var lastSpeechRoute: SpeechRoute? {
        get { stateLock.withLock { _lastSpeechRoute } }
        set { stateLock.withLock { _lastSpeechRoute = newValue } }
    }
    /// Exact string last handed to AVSpeech, for tests and device logs. Written from the audio
    /// queue when a file fails and the device voice takes over, so it is locked like the rest.
    private var _lastUtteranceSpeechString: String?
    private(set) var lastUtteranceSpeechString: String? {
        get { stateLock.withLock { _lastUtteranceSpeechString } }
        set { stateLock.withLock { _lastUtteranceSpeechString = newValue } }
    }
    /// On-device voice used when spoken text differs from the cached MP3, or when there is no MP3.
    private var _voiceSettings: BoardImportVoice = .default
    var voiceSettings: BoardImportVoice {
        get { stateLock.withLock { _voiceSettings } }
        set { stateLock.withLock { _voiceSettings = newValue } }
    }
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
        return steps.map { step in
            if case .utterance(let text) = step {
                return .utterance(spokenText(for: text))
            }
            return step
        }
    }

    /// Text sent to the synthesizer or to a server TTS request. A lone pronoun I
    /// becomes "eye" so every voice says the pronoun, not “capital I”. The tile
    /// and the message bar still show I. A longer phrase that contains I is unchanged.
    static let spokenPronounI = "eye"

    static func isLonePronounI(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines) == "I"
    }

    static func spokenText(for text: String) -> String {
        isLonePronounI(text) ? spokenPronounI : text
    }

    func speak(card: Card, spokenText: String? = nil, cache: AssetCache, api: APIClient) {
        PerfTrace.begin("audio")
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
            SpeakTrace.log("speak utterance slug=\(card.slug) word=\(card.word) text=\(Self.spokenText(for: spoken))")
            lastSpeechRoute = .deviceUtterance
            speakFallback(spoken)
            return
        }
        // A lone I must not play a starter or server MP3 that already says “capital I”.
        if Self.isLonePronounI(card.word) || Self.isLonePronounI(spokenText ?? "") {
            if cache.hasAudio(card.slug) {
                cache.removeAudio(card.slug)
            }
            SpeakTrace.log("speak pronoun I as \(Self.spokenPronounI) slug=\(card.slug)")
            lastSpeechRoute = .deviceUtterance
            speakFallback(Self.spokenPronounI)
            return
        }
        if voiceSettings.speaksButtonsWithDevice {
            SpeakTrace.log("speak device voice slug=\(card.slug) word=\(card.word)")
            lastSpeechRoute = .deviceUtterance
            speakFallback(card.word)
            return
        }
        SpeakTrace.log("speak slug=\(card.slug) word=\(card.word) audio=\(cache.audioURL(for: card.slug).path)")
        playNow(card: card, cache: cache, api: api)
    }

    /// Play each card's cached MP3 one after another. Does not concatenate a single phrase.
    /// When `spokenTexts` differs from the card word, that item uses AVSpeech instead of the MP3.
    func speakSequence(_ cards: [Card], spokenTexts: [String]? = nil, cache: AssetCache, api: APIClient) {
        PerfTrace.begin("audio")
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
                    await speakAndWait(text, token: token)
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
        PerfTrace.begin("audio")
        prepareSession()
        stop()
        lastSpeakSequence = []
        lastSpeakAudioURLs = []
        SpeakTrace.log("speak typed text=\(trimmed)")
        lastSpeechRoute = .deviceUtterance
        speakFallback(trimmed)
    }

    func stop() {
        playbackToken = UUID()
        audioPlayer?.stop()
        audioPlayer = nil
        streamPlayer?.pause()
        streamPlayer = nil
        if let observer = stateLock.withLock({ () -> NSObjectProtocol? in
            defer { _endObserver = nil }
            return _endObserver
        }) {
            NotificationCenter.default.removeObserver(observer)
        }
        audioQueue.async { [synthesizer] in
            if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        }
        // A stopped sequence must not stay parked on its utterance.
        Self.utteranceWaits.finishAll()
    }

    private func playNow(card: Card, cache: AssetCache, api: APIClient) {
        if cache.hasRecordedVoice(card.slug) {
            lastSpeechRoute = .recorded
            playFile(cache.recordedVoiceURL(for: card.slug), slug: card.slug, word: card.word, label: "recorded voice")
            return
        }
        if Self.isLonePronounI(card.word) {
            if cache.hasAudio(card.slug) {
                cache.removeAudio(card.slug)
            }
            lastSpeechRoute = .deviceUtterance
            speakFallback(Self.spokenPronounI)
            return
        }
        let local = cache.audioURL(for: card.slug)
        if cache.hasAudio(card.slug) {
            lastSpeechRoute = .cachedFile
            let token = playbackToken
            let word = card.word
            let slug = card.slug
            // Creating and starting the player can wait on the audio system (hundreds of ms
            // right after launch). Do it off the main thread; the visual tap feedback is instant.
            let queuedAt = CACurrentMediaTime()
            audioQueue.async { [self] in
                do {
                    let c0 = CACurrentMediaTime()
                    let ready = takePrepared(local)
                    let player = try ready ?? AVAudioPlayer(contentsOf: local)
                    let c1 = CACurrentMediaTime()
                    player.delegate = self
                    if ready == nil { player.prepareToPlay() } else { player.currentTime = 0 }
                    let c2 = CACurrentMediaTime()
                    SpeakTrace.log(String(format: "perf stage audio.create init=%.1f prepare=%.1f queueWait=%.1f", (c1 - c0) * 1000, (c2 - c1) * 1000, (c0 - queuedAt) * 1000))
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
            lastSpeechRoute = .remoteStream
            let item = AVPlayerItem(url: remote)
            let player = AVPlayer(playerItem: item)
            player.volume = MessageVolumeLevel.clamped(playbackVolume)
            ensurePlaybackSession()
            player.play()
            streamPlayer = player
            SpeakTrace.log("speak remote stream slug=\(card.slug) url=\(remote.absoluteString)")
            return
        }

        lastSpeechRoute = .deviceUtterance
        speakFallback(card.word)
    }

    @MainActor
    private func playAndWait(card: Card, cache: AssetCache, api: APIClient, token: UUID) async {
        guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
        if cache.hasRecordedVoice(card.slug) {
            lastSpeechRoute = .recorded
            await playFileAndWait(cache.recordedVoiceURL(for: card.slug), slug: card.slug, label: "recorded voice", token: token)
            return
        }
        if Self.isLonePronounI(card.word) {
            if cache.hasAudio(card.slug) {
                cache.removeAudio(card.slug)
            }
            lastSpeechRoute = .deviceUtterance
            await speakAndWait(Self.spokenPronounI, token: token)
            return
        }
        let local = cache.audioURL(for: card.slug)
        if cache.hasAudio(card.slug) {
            lastSpeechRoute = .cachedFile
            do {
                let player = try AVAudioPlayer(contentsOf: local)
                player.delegate = self
                player.prepareToPlay()
                let duration = player.duration
                guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
                audioPlayer = player
                startPlayer(player)
                if !Self.shouldStartStep(token: token, currentToken: playbackToken) {
                    player.stop()
                    return
                }
                SpeakTrace.log("speak-strip cached mp3 slug=\(card.slug) audio=\(local.path)")
                let wait = duration > 0.05 ? duration : 0.3
                try? await Task.sleep(for: .seconds(wait))
                return
            } catch {
                SpeakTrace.log("local mp3 failed, not fetching remote: \(error)")
                guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
                speakFallback(card.word)
                try? await Task.sleep(for: .milliseconds(600))
                return
            }
        }

        if let remote = api.absoluteURL(for: card.audioURL) {
            guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
            lastSpeechRoute = .remoteStream
            let item = AVPlayerItem(url: remote)
            let player = AVPlayer(playerItem: item)
            let done = PlaybackDone()
            guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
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
            stateLock.withLock {
                if _endObserver === observer { _endObserver = nil }
            }
            return
        }

        guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
        lastSpeechRoute = .deviceUtterance
        await speakAndWait(card.word, token: token)
    }

    /// Speak with the device voice and return when it finishes or is stopped. A long timeout
    /// guards against a synthesizer that never calls back.
    private func playFile(_ url: URL, slug: String, word: String, label: String) {
        let token = playbackToken
        audioQueue.async { [self] in
            do {
                let ready = takePrepared(url)
                let player = try ready ?? AVAudioPlayer(contentsOf: url)
                player.delegate = self
                if ready == nil { player.prepareToPlay() } else { player.currentTime = 0 }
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

    @MainActor
    private func playFileAndWait(_ url: URL, slug: String, label: String, token: UUID) async {
        guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            let duration = player.duration
            guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
            audioPlayer = player
            startPlayer(player)
            if !Self.shouldStartStep(token: token, currentToken: playbackToken) {
                player.stop()
                return
            }
            SpeakTrace.log("speak-strip \(label) slug=\(slug) audio=\(url.path)")
            let wait = duration > 0.05 ? duration : 0.3
            try? await Task.sleep(for: .seconds(wait))
        } catch {
            SpeakTrace.log("\(label) failed in strip: \(error)")
        }
    }

    @MainActor
    private func speakAndWait(_ text: String, token: UUID) async {
        guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
        let settings = voiceSettings
        if KokoroRuntime.isSelected(settings), let service = KokoroRuntime.service,
           let url = await service.clip(for: text, voice: KokoroRuntime.voiceKey(for: settings), speed: KokoroRuntime.speed(for: settings)) {
            guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
            if let player = try? AVAudioPlayer(contentsOf: url) {
                player.delegate = self
                guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
                audioPlayer = player
                startPlayer(player)
                if !Self.shouldStartStep(token: token, currentToken: playbackToken) {
                    player.stop()
                    return
                }
                try? await Task.sleep(for: .seconds(max(player.duration, 0.1)))
                return
            }
        }
        guard Self.shouldStartStep(token: token, currentToken: playbackToken) else { return }
        let waits = Self.utteranceWaits
        lastUtteranceSpeechString = Self.spokenText(for: text)
        SpeakTrace.log("utterance text=\(Self.spokenText(for: text))")
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            // The utterance is made and spoken on the audio queue, like every other utterance.
            onAudioQueueWhenVoiceReady(settings: settings) { [synthesizer, audioQueue] in
                guard Self.shouldStartStep(token: token, currentToken: self.playbackToken) else {
                    done.resume()
                    return
                } // stopped or replaced while the voice loaded
                let utterance = Self.makeUtterance(text, settings: settings, volume: self.playbackVolume)
                waits.wait(for: utterance, done: done)
                self.endSharedWarmUp()
                self.ensurePlaybackSession()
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
        lastUtteranceSpeechString = Self.spokenText(for: word)
        SpeakTrace.log("utterance text=\(Self.spokenText(for: word))")
        if KokoroRuntime.isSelected(settings), let service = KokoroRuntime.service {
            // Kokoro: cached clip plays at once. A miss synthesizes; past the deadline, or on any
            // failure, this one utterance is spoken by the Apple voice instead.
            let token = playbackToken
            service.clip(for: word, voice: KokoroRuntime.voiceKey(for: settings), speed: KokoroRuntime.speed(for: settings)) { [self] url, outcome in
                // A cached Kokoro clip needs no Apple voice, so it plays without waiting for the voice list.
                audioQueue.async { [self] in
                    guard playbackToken == token else { return }
                    if let url, let player = try? AVAudioPlayer(contentsOf: url) {
                        player.delegate = self
                        audioPlayer = player
                        startPlayer(player)
                        SpeakTrace.log("speak kokoro \(outcome) text=\(word)")
                    } else {
                        SpeakTrace.log("speak kokoro \(outcome), Apple voice for text=\(word)")
                        onAudioQueueWhenVoiceReady(settings: settings) { [self] in
                            guard playbackToken == token else { return }
                            endSharedWarmUp()
                            ensurePlaybackSession()
                            synthesizer.speak(Self.makeUtterance(word, settings: settings, volume: volume))
                        }
                    }
                }
            }
            return
        }
        let token = playbackToken
        onAudioQueueWhenVoiceReady(settings: settings) { [self, synthesizer] in
            guard self.playbackToken == token else { return } // stopped or replaced while the voice loaded
            self.endSharedWarmUp()
            self.ensurePlaybackSession()
            synthesizer.speak(Self.makeUtterance(word, settings: settings, volume: volume))
        }
    }

    static func makeUtterance(_ word: String, settings: BoardImportVoice, volume: Float = 1) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: spokenText(for: word))
        // An unknown or retired identifier (including after an iOS voice-list change)
        // must not leave the utterance silent: fall back to a language voice, then the default.
        let voiceId = VoiceChoice.resolvedId(saved: settings.voiceId, in: VoiceChoice.installedCached())
        // Never waits on the speech service: voice objects are loaded in the background.
        utterance.voice = VoiceObjects.voiceOrFallback(id: voiceId)
        let rate = max(0.1, min(settings.rate, 2.0))
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (0.92 * Float(rate))
        utterance.pitchMultiplier = Float(max(0.5, min(settings.pitch, 2.0))) * 1.05
        utterance.volume = MessageVolumeLevel.clamped(volume)
        return utterance
    }

    /// The voice id an utterance for these settings speaks with.
    static func utteranceVoiceId(settings: BoardImportVoice) -> String {
        VoiceChoice.resolvedId(saved: settings.voiceId, in: VoiceChoice.installedCached())
    }

    /// Runs body on audioQueue once the voice for these settings is known, so an utterance made
    /// before the voice objects finish loading still speaks in the chosen voice, as it did when
    /// the lookup ran inline. The wait happens off audioQueue, so nothing else queued there waits.
    private func onAudioQueueWhenVoiceReady(settings: BoardImportVoice, _ body: @escaping @Sendable () -> Void) {
        VoiceObjects.whenListReady { [audioQueue] in
            let id = Self.utteranceVoiceId(settings: settings)
            VoiceObjects.whenReady(id: id) { audioQueue.async(execute: body) }
        }
    }

    private func startPlayer(_ player: AVAudioPlayer) {
        let t0 = CACurrentMediaTime()
        ensurePlaybackSession()
        let t1 = CACurrentMediaTime()
        player.volume = MessageVolumeLevel.clamped(playbackVolume)
        player.play()
        let t2 = CACurrentMediaTime()
        PerfTrace.end("audio", String(format: "route=%@ session=%.1f play=%.1f", String(describing: lastSpeechRoute), (t1 - t0) * 1000, (t2 - t1) * 1000))
    }

    /// Playback ignores the hardware mute / Silent switch. That is essential for an AAC app.
    static let playbackCategory: AVAudioSession.Category = .playback
    static let playbackMode: AVAudioSession.Mode = .spokenAudio
    static let playbackOptions: AVAudioSession.CategoryOptions = [.duckOthers]

    /// Activate the spoken-audio playback session. Safe to call from tests.
    static func configurePlaybackSession(_ session: AVAudioSession = .sharedInstance()) throws {
        try session.setCategory(playbackCategory, mode: playbackMode, options: playbackOptions)
        try session.setActive(true)
    }

    /// Set up the audio session off the main thread. Called at launch, and again by any tap that
    /// finds the session not ready, so no tap ever waits for it: activating the session can take
    /// hundreds of milliseconds, and seconds on a simulator.
    func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            activateSession()
        }
    }

    // MARK: - Ready before the finger lifts

    private var _prepared: [(url: URL, player: AVAudioPlayer)] = []
    private static let preparedLimit = 4

    /// Called when a finger lands on a word: build and prepare its player now, off the main
    /// thread, so the tap that follows only has to press play (a player costs 10-30 ms to make).
    /// Only the cached-MP3 route; anything else is left for the tap to decide.
    func prepare(card: Card, cache: AssetCache) {
        let url: URL
        if cache.hasRecordedVoice(card.slug) {
            url = cache.recordedVoiceURL(for: card.slug)
        } else if cache.hasAudio(card.slug), !Self.isLonePronounI(card.word), !voiceSettings.speaksButtonsWithDevice {
            url = cache.audioURL(for: card.slug)
        } else {
            return
        }
        if stateLock.withLock({ _prepared.contains { $0.url == url } }) { return }
        audioQueue.async { [self] in
            guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
            player.delegate = self
            player.prepareToPlay()
            stateLock.withLock {
                _prepared.removeAll { $0.url == url }
                _prepared.append((url, player))
                if _prepared.count > Self.preparedLimit { _prepared.removeFirst() }
            }
        }
    }

    /// A player made by `prepare`, if one is waiting for this file. Each is used once.
    private func takePrepared(_ url: URL) -> AVAudioPlayer? {
        stateLock.withLock {
            guard let index = _prepared.firstIndex(where: { $0.url == url }) else { return nil }
            return _prepared.remove(at: index).player
        }
    }

    /// How many players are waiting. Tests read it.
    var preparedCount: Int { stateLock.withLock { _prepared.count } }

    // MARK: - Launch warm-up (issue #146)

    /// What the launch warm-up has finished. Tests read it.
    enum WarmStep: String, CaseIterable, Sendable { case session, player, voice }

    /// Silent in every way: zero volume and zero samples. It can never be heard, whatever else plays.
    static let warmUpVolume: Float = 0
    /// 0.1 s of 8 kHz mono silence. AVAudioPlayer sniffs the content, so it also stands in for an MP3 name.
    static let silentWarmUpWAV: Data = {
        let rate = 8000, samples = rate / 10
        var data = Data()
        func le32(_ v: Int) { var x = UInt32(v).littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func le16(_ v: Int) { var x = UInt16(v).littleEndian; data.append(Data(bytes: &x, count: 2)) }
        data.append(Data("RIFF".utf8)); le32(36 + samples * 2)
        data.append(Data("WAVEfmt ".utf8)); le32(16); le16(1); le16(1)
        le32(rate); le32(rate * 2); le16(2); le16(16)
        data.append(Data("data".utf8)); le32(samples * 2)
        data.append(Data(count: samples * 2))
        return data
    }()

    private var _warmStarted = false
    private var _warmRuns = 0
    private var _warmed: Set<WarmStep> = []
    private var _warmHolds: [AnyObject] = []
    private var _sharedWarmActive = false
    private var _utteranceSpoken = false
    private let warmQueue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.warm", qos: .userInitiated)

    var warmedSteps: Set<WarmStep> { stateLock.withLock { _warmed } }
    var launchWarmUpRuns: Int { stateLock.withLock { _warmRuns } }

    private func markWarm(_ step: WarmStep) { stateLock.withLock { _ = _warmed.insert(step) } }
    private func hold(_ object: AnyObject) { stateLock.withLock { _warmHolds.append(object) } }
    private func release(_ object: AnyObject) { stateLock.withLock { _warmHolds.removeAll { $0 === object } } }

    /// Pay the one-time audio costs now, off the main thread, so the first tap is as quick as the
    /// second: the audio session, the first AVAudioPlayer (it loads the audio codecs and the
    /// render path; 200-1000 ms on an iPad), and the first device-voice render. Everything is
    /// silent (zero volume, or rendered to a buffer nobody plays), uses private players that
    /// `stop()` never touches, and shares no state with a tap. Runs once per player.
    /// `sampleAudio` should be a real cached clip, so its codec is the one that gets loaded.
    func launchWarmUp(sampleAudio: URL? = nil, completion: (() -> Void)? = nil) {
        let first = stateLock.withLock { () -> Bool in
            defer { _warmStarted = true }
            if !_warmStarted { _warmRuns += 1 }
            return !_warmStarted
        }
        guard first else {
            warmQueue.async { completion?() }
            return
        }
        let settings = voiceSettings
        warmQueue.async { [self] in
            activateSession()
            if sessionReady { markWarm(.session) }
            warmPlayer(sample: sampleAudio)
            warmVoice(settings: settings)
            completion?()
        }
    }

    private func warmPlayer(sample: URL?) {
        let player = sample.flatMap { try? AVAudioPlayer(contentsOf: $0) }
            ?? (try? AVAudioPlayer(data: Self.silentWarmUpWAV, fileTypeHint: AVFileType.wav.rawValue))
        guard let player else { return }
        player.volume = Self.warmUpVolume
        player.prepareToPlay()
        player.play()
        hold(player)
        markWarm(.player)
        warmQueue.asyncAfter(deadline: .now() + 0.3) { [self] in
            // The silent clip has already ended, so its end-of-play perform may be queued (#189).
            PlayerRetirement.retire(player)
            release(player)
        }
    }

    /// Render a word with the device voice into a buffer that is thrown away: the voice loads
    /// without any sound and without touching the audio session. It runs on the shared
    /// synthesizer, because the first `speak` on a synthesizer pays its own connection cost
    /// (about 45 ms on an iPhone), and that is the synthesizer a tap on "I" will use. It goes through
    /// `audioQueue`, in order with every utterance a tap starts; `endSharedWarmUp` cancels it first.
    /// Runs the voice warm-up, but never holds the launch warm-up (and its completion) for more
    /// than a few seconds. On a loaded simulator `AVSpeechSynthesisVoice.speechVoices()` and
    /// `AVSpeechSynthesisVoice(identifier:)` can block for a minute or more, which made the
    /// warm-up look hung. The voice still warms in the background once the lookup returns.
    private func warmVoice(settings: BoardImportVoice) {
        let finished = DispatchSemaphore(value: 0)
        Self.voiceWarmUpQueue.async { [self] in
            warmVoiceNow(settings: settings)
            finished.signal()
        }
        _ = finished.wait(timeout: .now() + Self.voiceWarmUpLimit)
    }

    private static let voiceWarmUpQueue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.voicewarm", qos: .userInitiated)
    private static let voiceWarmUpLimit: TimeInterval = 4

    private func warmVoiceNow(settings: BoardImportVoice) {
        // Render only after the first voice lookups finish. Starting synthesis alongside them
        // crashed inside Apple's TextToSpeech service. warmVoice still returns after its limit.
        VoiceObjects.waitForInitialLoad()
        let utterance = Self.makeUtterance("ready", settings: settings, volume: Self.warmUpVolume)
        let finished = DispatchSemaphore(value: 0)
        let once = NSLock()
        var signalled = false
        audioQueue.async { [self, synthesizer] in
            let go = stateLock.withLock { () -> Bool in
                guard !_utteranceSpoken else { return false }
                _sharedWarmActive = true
                return true
            }
            guard go else { finished.signal(); return }
            synthesizer.write(utterance) { [self] buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength == 0 else { return }
                stateLock.withLock { _sharedWarmActive = false }
                once.withLock { if !signalled { signalled = true; finished.signal() } }
            }
        }
        if finished.wait(timeout: .now() + 4) == .success, !stateLock.withLock({ _utteranceSpoken }) { markWarm(.voice) }
    }

    /// Called on `audioQueue` right before a tap's utterance starts: a warm-up render still in flight
    /// on the shared synthesizer is cancelled, so the tap's words never queue behind it.
    private func endSharedWarmUp() {
        let cancel = stateLock.withLock { () -> Bool in
            defer { _utteranceSpoken = true; _sharedWarmActive = false }
            return _sharedWarmActive
        }
        if cancel { synthesizer.stopSpeaking(at: .immediate) }
    }

    /// Never blocks. If the session is ready this is a no-op; otherwise setup continues in the
    /// background and this tap plays with whatever session is current.
    private func prepareSession() {
        // A plain read: taking `sessionLock` here would wait for a setup that is in progress.
        if !sessionReady { warmUp() }
    }

    /// Re-assert `.playback` right before sound starts (already off the main thread
    /// for file and utterance playback). After an interruption the category can fall
    /// back to one that respects Silent mode, and a stale `sessionReady` would leave
    /// the next tap mute.
    private func ensurePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        if sessionReady, session.category == Self.playbackCategory { return }
        activateSession()
    }

    private func activateSession() {
        guard sessionLock.try() else { return } // another setup is already running
        let session = AVAudioSession.sharedInstance()
        if sessionReady, session.category == Self.playbackCategory {
            sessionLock.unlock()
            return
        }
        // Release the lock before talking to the audio session. setCategory /
        // setActive may hop to the main thread, and holding the lock across
        // that hop can stall a tap's main-thread feedback.
        sessionLock.unlock()
        do {
            try Self.configurePlaybackSession(session)
            sessionLock.lock()
            sessionReady = true
            sessionLock.unlock()
        } catch {
            sessionLock.lock()
            sessionReady = false
            sessionLock.unlock()
            SpeakTrace.log("audio session failed: \(error)")
        }
    }
}

/// An AVAudioPlayer that reaches its end queues a perform on the main thread that messages the
/// player without retaining it. Freeing the player before that perform runs crashed a two-clip
/// Speak (#189: -[AVAudioPlayer performSelector:withObject:] sent to a deallocated instance),
/// because the second clip replaced the first right at its end. A retired player is stopped and
/// kept alive, then dropped by our own main-thread perform: performs run in order, so any perform
/// the player had already queued runs while it is still alive.
nonisolated final class PlayerRetirement: NSObject, @unchecked Sendable {
    private var player: AVAudioPlayer?

    private init(_ player: AVAudioPlayer) {
        self.player = player
    }

    static func retire(_ player: AVAudioPlayer, after delay: TimeInterval = 1) {
        player.stop()
        let holder = PlayerRetirement(player)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            holder.performSelector(onMainThread: #selector(drop), with: nil, waitUntilDone: false)
        }
    }

    @objc private func drop() {
        player = nil
    }
}

nonisolated private final class PlaybackDone: @unchecked Sendable {
    private let lock = NSLock()
    private var _flag = false
    var flag: Bool {
        get { lock.withLock { _flag } }
        set { lock.withLock { _flag = newValue } }
    }
}

nonisolated enum SpeakTrace {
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
            append(line, to: dir.appendingPathComponent("speak.log", isDirectory: false), maxBytes: maxLogBytes)
        }
    }

    /// One log file never passes this; older lines move to `speak.log.1` (one generation kept).
    static let maxLogBytes = 512 * 1024

    /// Appends a line, rotating first if the file is full. Never throws or traps: the legacy
    /// `FileHandle.write(_:)` raised an Objective-C exception (an app crash) when the disk was
    /// full, so this uses the throwing API and drops the line on any error.
    static func append(_ line: String, to url: URL, maxBytes: Int) {
        let data = Data((line + "\n").utf8)
        let fileManager = FileManager.default
        if let size = (try? fileManager.attributesOfItem(atPath: url.path))?[.size] as? Int,
           size + data.count > maxBytes {
            let old = url.appendingPathExtension("1")
            try? fileManager.removeItem(at: old)
            try? fileManager.moveItem(at: url, to: old)
        }
        do {
            if fileManager.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            // Disk full or file unwritable: the log is best-effort, speech must go on.
        }
    }
}

/// Continuations waiting for an utterance to finish, keyed by the utterance. Each resumes once.
nonisolated private final class UtteranceWaits: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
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

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        PerfTrace.end("audio", "route=utterance")
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(utterance)
    }
}

/// Pure token-gated sequence model matching tests/shared/cases/speech-stale-token.json (#154).
nonisolated struct SpeechTokenGate {
    private(set) var currentToken = UUID()
    private(set) var isPlaying = false
    private var queue: [String] = []

    var pendingCount: Int { queue.count }

    mutating func startSequence(_ steps: [String]) -> (token: UUID, started: String?) {
        currentToken = UUID()
        isPlaying = false
        queue = steps
        return (currentToken, startNext())
    }

    mutating func stop() -> UUID {
        currentToken = UUID()
        isPlaying = false
        queue.removeAll()
        return currentToken
    }

    mutating func tryStartStep(token: UUID, word: String) -> String? {
        guard SpeechPlayer.shouldStartStep(token: token, currentToken: currentToken) else { return nil }
        isPlaying = true
        return word
    }

    mutating func complete(token: UUID) -> String? {
        guard SpeechPlayer.shouldStartStep(token: token, currentToken: currentToken) else { return nil }
        isPlaying = false
        return startNext()
    }

    private mutating func startNext() -> String? {
        guard !isPlaying, !queue.isEmpty else { return nil }
        let next = queue.removeFirst()
        isPlaying = true
        return next
    }
}
