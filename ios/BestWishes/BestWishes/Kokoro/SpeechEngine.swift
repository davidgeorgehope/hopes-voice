import Foundation

/// Audio produced by a neural engine: mono float samples.
nonisolated struct SynthesizedClip: Sendable, Equatable {
    var samples: [Float]
    var sampleRate: Int
}

/// An on-device engine that turns text into audio we can cache and replay. Kokoro is one.
/// The Apple voice is not behind this: AVSpeechSynthesizer speaks directly and stays the fallback
/// for any utterance an engine cannot produce quickly.
nonisolated protocol SpeechEngine: Sendable {
    var engineId: String { get }
    func synthesize(_ text: String, voice: String, speed: Double) throws -> SynthesizedClip
}

nonisolated enum SpeechEngineError: Error, Equatable {
    case unavailable(String)
    case unsupportedText
}
