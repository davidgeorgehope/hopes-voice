import Foundation

/// Gets a playable clip for a piece of text: from the disk cache, or by synthesizing within a deadline.
/// When the engine is slow (over `deadline`) or fails, the caller gets nil and speaks with the Apple
/// voice for that utterance. A slow synthesis still finishes in the background and is cached, so the
/// next tap is instant.
nonisolated final class SpeechClipService: @unchecked Sendable {
    enum Outcome: Equatable, Sendable {
        case cacheHit
        case synthesized
        case timedOut
        case failed
    }

    let engine: SpeechEngine
    let cache: SpeechClipCache
    let deadline: TimeInterval
    private let engineLock = NSLock()
    private let tapQueue = DispatchQueue(label: "hopesvoice.neural.tap", qos: .userInitiated)
    private let prerenderQueue = DispatchQueue(label: "hopesvoice.neural.prerender", qos: .utility)
    private let stateLock = NSLock()
    private var prerenderGeneration = 0
    private var _lastOutcome: Outcome?
    private var _engineCalls = 0

    init(engine: SpeechEngine, cache: SpeechClipCache, deadline: TimeInterval = 0.4) {
        self.engine = engine
        self.cache = cache
        self.deadline = deadline
    }

    var lastOutcome: Outcome? { stateLock.withLock { _lastOutcome } }
    var engineCalls: Int { stateLock.withLock { _engineCalls } }

    func key(text: String, voice: String, speed: Double) -> String {
        SpeechClipCache.key(engine: engine.engineId, voice: voice, speed: speed, text: text)
    }

    /// Synthesizes into the cache (no deadline). Returns the cached URL, or nil on failure.
    @discardableResult
    private func ensure(text: String, voice: String, speed: Double) -> URL? {
        let key = key(text: text, voice: voice, speed: speed)
        if let hit = cache.existing(forKey: key) { return hit }
        engineLock.lock(); defer { engineLock.unlock() }
        if let hit = cache.existing(forKey: key) { return hit } // another request finished it meanwhile
        stateLock.withLock { _engineCalls += 1 }
        do {
            let clip = try engine.synthesize(SpeechClipCache.spokenText(for: text), voice: voice, speed: speed)
            return cache.store(clip, forKey: key)
        } catch {
            SpeakTrace.log("neural synth failed text=\(text) error=\(error)")
            return nil
        }
    }

    func clip(for text: String, voice: String, speed: Double, deadline deadlineOverride: TimeInterval? = nil, completion: @escaping @Sendable (URL?, Outcome) -> Void) {
        let key = key(text: text, voice: voice, speed: speed)
        if let hit = cache.existing(forKey: key) {
            stateLock.withLock { _lastOutcome = .cacheHit }
            completion(hit, .cacheHit)
            return
        }
        let once = Once<(URL?, Outcome)> { [weak self] value in
            self?.stateLock.withLock { self?._lastOutcome = value.1 }
            completion(value.0, value.1)
        }
        tapQueue.async { [self] in
            if let url = ensure(text: text, voice: voice, speed: speed) {
                once.fire((url, .synthesized))
            } else {
                once.fire((nil, .failed))
            }
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + (deadlineOverride ?? deadline)) {
            once.fire((nil, .timedOut))
        }
    }

    func clip(for text: String, voice: String, speed: Double) async -> URL? {
        await withCheckedContinuation { continuation in
            clip(for: text, voice: voice, speed: speed) { url, _ in continuation.resume(returning: url) }
        }
    }

    /// Renders texts into the cache in the background at low priority, skipping what is cached.
    /// A newer call (new voice, new page) cancels the rest of the older one.
    func prerender(_ texts: [String], voice: String, speed: Double) {
        let generation = stateLock.withLock { () -> Int in prerenderGeneration += 1; return prerenderGeneration }
        var seen = Set<String>()
        let unique = texts.filter { seen.insert(SpeechClipCache.spokenText(for: $0)).inserted }
        prerenderQueue.async { [self] in
            for text in unique {
                if stateLock.withLock({ prerenderGeneration }) != generation { return }
                ensure(text: text, voice: voice, speed: speed)
            }
        }
    }

    func cancelPrerender() {
        stateLock.withLock { prerenderGeneration += 1 }
    }

    /// Blocks until queued prerender work has drained. For tests.
    func waitForPrerender() {
        prerenderQueue.sync {}
    }
}

/// Fires its action exactly once, whichever caller gets there first.
nonisolated final class Once<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private let action: (Value) -> Void

    init(_ action: @escaping (Value) -> Void) { self.action = action }

    func fire(_ value: Value) {
        lock.lock()
        if done { lock.unlock(); return }
        done = true
        lock.unlock()
        action(value)
    }
}
