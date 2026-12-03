import Foundation
import os

/// Kokoro-82M (Apache-2.0) on ONNX Runtime. The session loads on first use, not at launch.
nonisolated final class KokoroEngine: SpeechEngine, @unchecked Sendable {
    let engineId = KokoroSupport.engineId
    static let sampleRate = 24_000
    static let styleWidth = 256
    static let maxTokens = 510

    private let modelPath: String
    private let lexiconURL: URL
    private let voiceDirectory: URL
    private let lock = NSLock()
    private var session: OnnxRuntimeSession?
    private var phonemizer: KokoroPhonemizer?
    private var styles: [String: [Float]] = [:]

    init(modelPath: String, lexiconURL: URL, voiceDirectory: URL) {
        self.modelPath = modelPath
        self.lexiconURL = lexiconURL
        self.voiceDirectory = voiceDirectory
    }

    /// Engine over the files in the app bundle and the downloaded model.
    static func bundled(bundle: Bundle = .main, modelPath: String = KokoroModelStore.modelURL.path) -> KokoroEngine? {
        guard let lexicon = bundle.url(forResource: "cmu-lexicon", withExtension: "txt") else { return nil }
        return KokoroEngine(modelPath: modelPath, lexiconURL: lexicon, voiceDirectory: bundle.bundleURL)
    }

    private func loaded() throws -> (OnnxRuntimeSession, KokoroPhonemizer) {
        lock.lock(); defer { lock.unlock() }
        if let session, let phonemizer { return (session, phonemizer) }
        guard FileManager.default.fileExists(atPath: modelPath) else {
            throw SpeechEngineError.unavailable("Kokoro model is not installed")
        }
        #if !targetEnvironment(simulator)
        if os_proc_available_memory() < 1_200_000_000 {
            throw SpeechEngineError.unavailable("not enough free memory to load Kokoro")
        }
        #endif
        let phonemizer = try self.phonemizer ?? KokoroPhonemizer(lexiconURL: lexiconURL)
        let session = try OnnxRuntimeSession(modelPath: modelPath)
        self.phonemizer = phonemizer
        self.session = session
        return (session, phonemizer)
    }

    /// Frees the model (about 0.8 GB while running), for example when the voice is switched off.
    func unload() {
        lock.lock(); defer { lock.unlock() }
        session = nil
    }

    func warmUp() { _ = try? loaded() }

    private func style(for voice: String) throws -> [Float] {
        lock.lock(); defer { lock.unlock() }
        if let cached = styles[voice] { return cached }
        let url = voiceDirectory.appendingPathComponent("kokoro-voice-\(voice).f32")
        guard KokoroSupport.voices.contains(where: { $0.key == voice }),
              let data = try? Data(contentsOf: url),
              data.count == Self.maxTokens * Self.styleWidth * 4 else {
            throw SpeechEngineError.unavailable("unknown Kokoro voice \(voice)")
        }
        let floats = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        styles[voice] = floats
        return floats
    }

    func synthesize(_ text: String, voice: String, speed: Double) throws -> SynthesizedClip {
        let (session, phonemizer) = try loaded()
        guard let tokens = phonemizer.tokens(for: text) else { throw SpeechEngineError.unsupportedText }
        let tokens510 = Array(tokens.prefix(Self.maxTokens))
        let all = try style(for: voice)
        let row = tokens510.count - 1
        let styleVector = Array(all[(row * Self.styleWidth)..<((row + 1) * Self.styleWidth)])
        let audio = try session.runKokoro(tokens: [0] + tokens510 + [0], style: styleVector, speed: Float(speed))
        return SynthesizedClip(samples: Self.trimmed(audio), sampleRate: Self.sampleRate)
    }

    /// Cuts near-silent lead-in and tail, keeping 30 ms, so a tap starts talking right away.
    static func trimmed(_ samples: [Float], threshold: Float = 0.003) -> [Float] {
        guard let first = samples.firstIndex(where: { abs($0) > threshold }),
              let last = samples.lastIndex(where: { abs($0) > threshold }) else { return samples }
        let pad = sampleRate * 30 / 1000
        let start = max(0, first - pad)
        let end = min(samples.count, last + pad + 1)
        return Array(samples[start..<end])
    }
}

/// The app-wide neural speech service, created on first use.
nonisolated enum KokoroRuntime {
    private static let lock = NSLock()
    private static var _engine: KokoroEngine?
    private static var _service: SpeechClipService?

    static var service: SpeechClipService? {
        lock.lock(); defer { lock.unlock() }
        if let _service { return _service }
        guard let engine = KokoroEngine.bundled() else { return nil }
        let service = SpeechClipService(engine: engine, cache: .shared)
        _engine = engine
        _service = service
        return service
    }

    /// True when this board's voice is a Kokoro voice and Kokoro can run on this device right now.
    static func isSelected(_ voice: BoardImportVoice) -> Bool {
        voice.engine == KokoroSupport.engineId
            && KokoroSupport.isKokoroVoiceId(voice.voiceId)
            && KokoroSupport.currentAvailability == .available
    }

    static func speed(for voice: BoardImportVoice) -> Double { KokoroSupport.speed(forRate: voice.rate) }
    static func voiceKey(for voice: BoardImportVoice) -> String { KokoroSupport.voiceKey(fromId: voice.voiceId) }

    static func warmUp() {
        DispatchQueue.global(qos: .utility).async { _ = service; _engine?.warmUp() }
    }

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        _engine?.unload()
        _engine = nil
        _service = nil
    }

    /// Background pre-render for a board's words. No-op unless Kokoro is the selected voice.
    static func prerender(_ texts: [String], voice: BoardImportVoice) {
        guard isSelected(voice), let service else { return }
        service.prerender(texts, voice: voiceKey(for: voice), speed: speed(for: voice))
    }
}
