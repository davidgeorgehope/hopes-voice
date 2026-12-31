import AVFoundation

/// One device voice a caregiver can pick, described in plain words.
struct VoiceChoice: Equatable, Identifiable, Sendable {
    enum Quality: Int, Comparable, Sendable {
        case standard = 0, enhanced = 1, premium = 2
        static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
    }

    let id: String
    let name: String
    let language: String
    let quality: Quality
    /// An iOS Personal Voice the person made themselves. Only listed once they allow it.
    var isPersonal = false
    /// A bundled neural Kokoro voice (needs the downloaded model). Never chosen automatically.
    var isKokoro = false

    /// "Samantha · US", "Ava · US · Enhanced".
    var label: String {
        var parts = [name, Self.regionName(language)]
        if isPersonal { parts.append("Personal Voice") }
        if isKokoro { parts.append("Kokoro") }
        switch quality {
        case _ where isKokoro: break
        case .standard: break
        case .enhanced: parts.append("Enhanced")
        case .premium: parts.append("Premium")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func regionName(_ language: String) -> String {
        let region = language.split(separator: "-").dropFirst().first.map(String.init) ?? ""
        switch region {
        case "US": return "US"
        case "GB": return "UK"
        case "AU": return "Australia"
        case "IE": return "Ireland"
        case "ZA": return "South Africa"
        case "IN": return "India"
        case "CA": return "Canada"
        case "NZ": return "New Zealand"
        default: return region
        }
    }

    /// English voices, best sounding first, then US before other English, then by name.
    /// Novelty voices (whispering, bells, robots) are left out: they are not voices to talk with.
    static func choices(from voices: [VoiceChoice]) -> [VoiceChoice] {
        let novelty = ["Albert", "Bad News", "Bahh", "Bells", "Boing", "Bubbles", "Cellos", "Good News",
                       "Jester", "Organ", "Superstar", "Trinoids", "Whisper", "Wobble", "Zarvox", "Junior", "Ralph",
                       "Fred", "Kathy"]
        var seen = Set<String>()
        return voices
            .filter { $0.language.lowercased().hasPrefix("en") }
            .filter { v in !novelty.contains { v.name.hasPrefix($0) } && !v.id.contains("eloquence") && !v.id.contains("speech.synthesis.voice") }
            .filter { seen.insert($0.id).inserted }
            .sorted { a, b in
                if a.isPersonal != b.isPersonal { return a.isPersonal }
                if a.quality != b.quality { return a.quality > b.quality }
                let aUS = a.language == "en-US", bUS = b.language == "en-US"
                if aUS != bUS { return aUS }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    static var installed: [VoiceChoice] {
        choices(from: AppleVoiceAccess.perform { AVSpeechSynthesisVoice.speechVoices().map { voice in
            let quality: Quality
            switch voice.quality {
            case .premium: quality = .premium
            case .enhanced: quality = .enhanced
            default: quality = .standard
            }
            var personal = false
            if #available(iOS 17.0, *) { personal = voice.voiceTraits.contains(.isPersonalVoice) }
            return VoiceChoice(id: voice.identifier, name: voice.name, language: voice.language, quality: quality, isPersonal: personal)
        } })
    }

    /// The voice a board that never picked one should use: the highest quality (Premium, then
    /// Enhanced, then standard) in the device's language and region, else US English, else any
    /// English. A Personal Voice is never chosen automatically; a person picks that on purpose.
    static func best(in choices: [VoiceChoice], locale: String = Locale.current.identifier) -> VoiceChoice? {
        let candidates = choices.filter { !$0.isPersonal && !$0.isKokoro }
        let wanted = locale.replacingOccurrences(of: "_", with: "-")
        for region in [wanted, "en-US"] {
            let local = candidates.filter { $0.language == region }
            if let top = local.max(by: { $0.quality < $1.quality }), top.quality > .standard { return top }
        }
        let anyEnglish = candidates.max { $0.quality < $1.quality }
        if let anyEnglish, anyEnglish.quality > .standard { return anyEnglish }
        return candidates.first { $0.language == wanted } ?? candidates.first { $0.language == "en-US" } ?? candidates.first
    }

    /// Kokoro voices for the picker. Empty unless Kokoro can run here: enough memory and the model installed.
    static func kokoroChoices(availability: KokoroAvailability) -> [VoiceChoice] {
        guard availability == .available else { return [] }
        return KokoroSupport.voices.map {
            VoiceChoice(id: $0.id, name: $0.name, language: "en-US", quality: .premium, isPersonal: false, isKokoro: true)
        }
    }

    /// Everything the picker shows: Apple voices, then Kokoro voices when they are available.
    static func pickerChoices(apple: [VoiceChoice], availability: KokoroAvailability) -> [VoiceChoice] {
        apple + kokoroChoices(availability: availability)
    }

    /// The stock compact voice saved on every board that never chose a voice.
    static let stockDefaultId = BoardImportVoice.default.voiceId

    /// Voice to speak with. The stock default, or a voice that was removed from the device,
    /// upgrades to the best installed one. Any other saved voice is kept as chosen.
    static func resolvedId(saved: String, in choices: [VoiceChoice]) -> String {
        if KokoroSupport.isKokoroVoiceId(saved) {
            // Kokoro voices are kept while they can run; otherwise the Apple voice speaks instead.
            return choices.contains(where: { $0.id == saved }) ? saved : (best(in: choices)?.id ?? stockDefaultId)
        }
        if saved != stockDefaultId, choices.contains(where: { $0.id == saved }) { return saved }
        guard let best = best(in: choices) else { return saved }
        if saved == stockDefaultId, best.quality == .standard { return saved }
        return best.id
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cached: (at: Date, choices: [VoiceChoice])?

    /// Installed voices, refreshed at most every 30 s so a tap never waits on the voice list.
    private static let refreshQueue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.voicelist", qos: .utility)
    nonisolated(unsafe) private static var refreshing = false

    /// Installed voices, refreshed at most every 30 s. Never waits: `installedCached` used to hold
    /// `cacheLock` while calling `AVSpeechSynthesisVoice.speechVoices()`, which can block for a
    /// minute or more on a loaded simulator, and every tap's utterance waited on that lock behind
    /// the launch warm-up. A stale list is returned while a refresh runs in the background. Before
    /// the first list arrives the answer is empty, and `resolvedId` then keeps the saved voice.
    static func installedCached() -> [VoiceChoice] {
        VoiceObjects.preload()
        cacheLock.lock()
        let snapshot = cached
        let stale = snapshot.map { Date().timeIntervalSince($0.at) >= 30 } ?? true
        let startRefresh = stale && !refreshing
        if startRefresh { refreshing = true }
        cacheLock.unlock()
        if startRefresh {
            refreshQueue.async {
                let (voices, fresh) = AppleVoiceAccess.perform { () -> ([AVSpeechSynthesisVoice], [VoiceChoice]) in
                    let voices = AVSpeechSynthesisVoice.speechVoices()
                    let fresh = choices(from: voices.map { voice in
                        let quality: Quality
                        switch voice.quality {
                        case .premium: quality = .premium
                        case .enhanced: quality = .enhanced
                        default: quality = .standard
                        }
                        var personal = false
                        if #available(iOS 17.0, *) { personal = voice.voiceTraits.contains(.isPersonalVoice) }
                        return VoiceChoice(id: voice.identifier, name: voice.name, language: voice.language, quality: quality, isPersonal: personal)
                    })
                    return (voices, fresh)
                }
                VoiceObjects.store(voices)
                cacheLock.lock()
                cached = (Date(), fresh)
                refreshing = false
                cacheLock.unlock()
            }
        }
        return snapshot?.choices ?? []
    }

    /// The saved voice if it is still on this device, else the first choice, so the picker
    /// never shows a blank selection.
    static func selection(saved: String, in choices: [VoiceChoice]) -> String {
        if choices.contains(where: { $0.id == saved }) { return saved }
        return choices.first?.id ?? saved
    }

    static let sample = "Hi! I want more, please."
}

/// Voice objects for speaking, kept so a tap never waits on the speech service to look one up.
/// On a loaded simulator AVSpeechSynthesisVoice(identifier:) and speechVoices() can block for
/// a minute or more, and makeUtterance ran the identifier lookup on audioQueue for every tap.
/// The objects come from the background voice-list refresh. Speaking never calls
/// AVSpeechSynthesisVoice(identifier:) or a language lookup itself. While the voice an utterance
/// needs is still loading, the utterance waits off the audio queue (whenReady) and is spoken in
/// that voice once it arrives, so an early tap is not spoken in a different voice.
enum VoiceObjects {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var byId: [String: AVSpeechSynthesisVoice] = [:]
    nonisolated(unsafe) private static var languages: [String: AVSpeechSynthesisVoice] = [:]
    nonisolated(unsafe) private static var listLoaded = false
    nonisolated(unsafe) private static var looking = Set<String>()
    nonisolated(unsafe) private static var preloadStarted = false
    nonisolated(unsafe) private static var languagesDone = false
    private static let queue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.voiceobject", qos: .userInitiated)

    /// Starts loading the language voices in the background, once per process.
    static func preload() {
        lock.lock()
        let start = !preloadStarted
        preloadStarted = true
        lock.unlock()
        guard start else { return }
        queue.async {
            for language in ["en-US", "en-GB"] {
                guard let voice = AppleVoiceAccess.perform({ AVSpeechSynthesisVoice(language: language) }) else { continue }
                lock.lock(); languages[language] = voice; lock.unlock()
            }
            lock.lock(); languagesDone = true; lock.unlock()
            notifyWaiters()
        }
    }

    /// Called on the refresh queue with the list it just read.
    static func store(_ voices: [AVSpeechSynthesisVoice]) {
        lock.lock()
        for voice in voices { byId[voice.identifier] = voice }
        listLoaded = true
        lock.unlock()
        notifyWaiters()
    }

    nonisolated(unsafe) private static var missing = Set<String>()
    nonisolated(unsafe) private static var waiters: [@Sendable () -> Void] = []

    nonisolated(unsafe) private static var initialWaiters: [@Sendable () -> Void] = []

    /// Blocks the background voice warm-up queue until the first voice list and the language
    /// voices have loaded. Never call this from the main thread or the audio queue.
    static func waitForInitialLoad() {
        _ = VoiceChoice.installedCached()
        let ready = DispatchSemaphore(value: 0)
        lock.lock()
        if listLoaded && languagesDone {
            lock.unlock()
            return
        }
        initialWaiters.append { ready.signal() }
        lock.unlock()
        ready.wait()
    }

    private static func notifyWaiters() {
        lock.lock()
        let initial = (listLoaded && languagesDone) ? initialWaiters : []
        if listLoaded && languagesDone { initialWaiters = [] }
        let pending = waiters
        waiters = []
        lock.unlock()
        for waiter in initial { waiter() }
        for waiter in pending { queue.async(execute: waiter) }
    }

    /// Runs body on the voice-object queue once the installed-voice list has been read, so the
    /// voice is chosen from the same list main chose from (the stock default upgrades to the best
    /// installed voice). Never blocks the caller.
    static func whenListReady(_ body: @escaping @Sendable () -> Void) {
        preload()
        lock.lock()
        if listLoaded { lock.unlock(); queue.async(execute: body); return }
        waiters.append { whenListReady(body) }
        lock.unlock()
        _ = VoiceChoice.installedCached() // makes sure the background list refresh is running
    }

    /// Runs body on the voice-object queue now if the voice for this utterance is decided,
    /// otherwise once a lookup finishes. Never blocks the caller. The waiter is registered
    /// before the check, under the same lock notifyWaiters uses, so a lookup that finishes in
    /// between cannot drop it.
    static func whenReady(id: String, _ body: @escaping @Sendable () -> Void) {
        _ = voice(id: id) // starts the background lookup if the voice is not known yet
        lock.lock()
        if isDecidedLocked(id: id) { lock.unlock(); queue.async(execute: body); return }
        waiters.append { whenReady(id: id, body) }
        lock.unlock()
    }

    private static func isDecidedLocked(id: String) -> Bool {
        if byId[id] != nil { return true }
        if listLoaded || missing.contains(id) {
            // Falls back to a language voice, unless those are still loading too.
            return languages["en-US"] != nil || languages["en-GB"] != nil || languagesDone
        }
        return false
    }

    /// The voice for id, or nil if it is not known yet (or no longer installed).
    static func voice(id: String) -> AVSpeechSynthesisVoice? {
        lock.lock()
        if let hit = byId[id] { lock.unlock(); return hit }
        let loaded = listLoaded
        // Once the list is in, a missing id is an unknown or retired voice: the caller falls back.
        let start = !loaded && !missing.contains(id) && looking.insert(id).inserted
        lock.unlock()
        if start {
            queue.async {
                let voice = AppleVoiceAccess.perform { AVSpeechSynthesisVoice(identifier: id) }
                lock.lock()
                if let voice { byId[id] = voice } else { missing.insert(id) }
                looking.remove(id)
                lock.unlock()
                notifyWaiters()
            }
        }
        return nil
    }

    /// The voice for this utterance: the voice for id, else en-US, else en-GB, else nil (system default).
    static func voiceOrFallback(id: String) -> AVSpeechSynthesisVoice? {
        if let hit = voice(id: id) { return hit }
        return languageVoice()
    }

    /// en-US, else en-GB, if loaded. Nil until then; the system default voice speaks.
    static func languageVoice() -> AVSpeechSynthesisVoice? {
        lock.lock(); defer { lock.unlock() }
        return languages["en-US"] ?? languages["en-GB"]
    }
}

/// Apple's text-to-speech service crashed when launch looked up voices on two queues while the
/// warm-up rendered speech (#198). Callers never hold a cache lock while taking this lock, so
/// cached voice reads and taps do not wait for it.
nonisolated enum AppleVoiceAccess {
    private static let lock = NSRecursiveLock()

    static func perform<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
