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
        choices(from: AVSpeechSynthesisVoice.speechVoices().map { voice in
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
    static func installedCached() -> [VoiceChoice] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cached, Date().timeIntervalSince(cached.at) < 30 { return cached.choices }
        let fresh = installed
        cached = (Date(), fresh)
        return fresh
    }

    /// The saved voice if it is still on this device, else the first choice, so the picker
    /// never shows a blank selection.
    static func selection(saved: String, in choices: [VoiceChoice]) -> String {
        if choices.contains(where: { $0.id == saved }) { return saved }
        return choices.first?.id ?? saved
    }

    static let sample = "Hi! I want more, please."
}
