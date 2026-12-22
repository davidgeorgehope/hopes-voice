import XCTest
@testable import BestWishes

/// Test engine: counts calls, records the text it was given, can fail or be slow.
nonisolated final class StubEngine: SpeechEngine, @unchecked Sendable {
    let engineId = "stub"
    var delay: TimeInterval = 0
    var failure: Error?
    private let lock = NSLock()
    private var _texts: [String] = []
    var texts: [String] { lock.withLock { _texts } }

    func synthesize(_ text: String, voice: String, speed: Double) throws -> SynthesizedClip {
        lock.withLock { _texts.append(text) }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        if let failure { throw failure }
        return SynthesizedClip(samples: (0..<2400).map { sin(Float($0) * 0.05) * 0.5 }, sampleRate: 24_000)
    }
}

final class KokoroSpeechTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clips-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    private func service(_ engine: StubEngine, deadline: TimeInterval = 0.4) -> SpeechClipService {
        SpeechClipService(engine: engine, cache: SpeechClipCache(directory: dir), deadline: deadline)
    }

    private func clip(_ service: SpeechClipService, _ text: String, voice: String = "af_heart", speed: Double = 0.95) -> (URL?, SpeechClipService.Outcome) {
        let done = expectation(description: "clip \(text)")
        nonisolated(unsafe) var result: (URL?, SpeechClipService.Outcome) = (nil, .failed)
        service.clip(for: text, voice: voice, speed: speed) { url, outcome in
            result = (url, outcome)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return result
    }

    // MARK: Cache key and lookup

    func testKeyChangesWithEngineVoiceSpeedAndText() {
        let base = SpeechClipCache.key(engine: "kokoro", voice: "af_heart", speed: 0.95, text: "all done")
        XCTAssertEqual(base, SpeechClipCache.key(engine: "kokoro", voice: "af_heart", speed: 0.95, text: "all done"))
        XCTAssertNotEqual(base, SpeechClipCache.key(engine: "other", voice: "af_heart", speed: 0.95, text: "all done"))
        XCTAssertNotEqual(base, SpeechClipCache.key(engine: "kokoro", voice: "af_bella", speed: 0.95, text: "all done"))
        XCTAssertNotEqual(base, SpeechClipCache.key(engine: "kokoro", voice: "af_heart", speed: 1.0, text: "all done"))
        XCTAssertNotEqual(base, SpeechClipCache.key(engine: "kokoro", voice: "af_heart", speed: 0.95, text: "all gone"))
    }

    func testPronounISubstitutionHappensBeforeTheKey() {
        func key(_ text: String) -> String { SpeechClipCache.key(engine: "kokoro", voice: "af_heart", speed: 0.95, text: text) }
        XCTAssertEqual(key("I"), key("eye"))
        XCTAssertEqual(key(" I "), key("eye"))
        XCTAssertNotEqual(key("I want more"), key("eye want more"), "only a lone I is substituted")
        XCTAssertEqual(SpeechClipCache.spokenText(for: "I"), "eye")
        XCTAssertEqual(SpeechClipCache.spokenText(for: "I want more"), "I want more")
    }

    func testStoreAndLookup() throws {
        let cache = SpeechClipCache(directory: dir)
        XCTAssertNil(cache.existing(forKey: "missing"))
        let stored = try XCTUnwrap(cache.store(SynthesizedClip(samples: [0, 0.5, -0.5, 1], sampleRate: 24_000), forKey: "k"))
        XCTAssertEqual(cache.existing(forKey: "k"), stored)
        let data = try Data(contentsOf: stored)
        XCTAssertEqual(data.count, 44 + 4 * 2)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: data[8..<12], encoding: .ascii), "WAVE")
    }

    func testCacheStaysUnderItsSizeLimit() {
        let cache = SpeechClipCache(directory: dir, maxBytes: 20_000)
        for i in 0..<10 {
            cache.store(SynthesizedClip(samples: Array(repeating: 0.1, count: 2400), sampleRate: 24_000), forKey: "k\(i)")
        }
        let total = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]))?
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } ?? 0
        XCTAssertLessThanOrEqual(total, 20_000)
    }

    // MARK: Service: hit, miss, timeout, failure

    func testMissSynthesizesThenHitsTheCacheWithoutTheEngine() {
        let engine = StubEngine()
        let service = service(engine)
        let first = clip(service, "all done")
        XCTAssertEqual(first.1, .synthesized)
        XCTAssertNotNil(first.0)
        let second = clip(service, "all done")
        XCTAssertEqual(second.1, .cacheHit)
        XCTAssertEqual(second.0, first.0)
        XCTAssertEqual(engine.texts, ["all done"], "the second tap never reaches the engine")
    }

    func testEngineFailureFallsBackAndCachesNothing() {
        let engine = StubEngine()
        engine.failure = SpeechEngineError.unsupportedText
        let service = service(engine)
        let result = clip(service, "tinkerbellxyz")
        XCTAssertNil(result.0)
        XCTAssertEqual(result.1, .failed)
        XCTAssertEqual(service.cache.fileCount, 0)
    }

    func testSlowEngineTimesOutButStillFillsTheCacheForNextTime() {
        let engine = StubEngine()
        engine.delay = 0.5
        let service = service(engine, deadline: 0.1)
        let started = Date()
        let result = clip(service, "help me please")
        XCTAssertNil(result.0, "over the deadline: the caller speaks with the Apple voice")
        XCTAssertEqual(result.1, .timedOut)
        // Wall-clock time from the call to the callback. A loaded hosted runner can hold the test
        // thread for seconds after the deadline fired (4.4 s seen on CI, #198), so allow that stall.
        // The real check is the outcome above: if the deadline had not answered first, the engine's
        // clip would have come back as .synthesized once its 0.5 s delay ended.
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
        let deadline = Date().addingTimeInterval(3)
        while service.cache.fileCount == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(service.cache.fileCount, 1, "the slow synthesis still lands in the cache")
        XCTAssertEqual(clip(service, "help me please").1, .cacheHit)
    }

    func testLonePronounIReachesTheEngineAsEyeAndSharesOneClip() {
        let engine = StubEngine()
        let service = service(engine)
        XCTAssertNotNil(clip(service, "I").0)
        XCTAssertEqual(clip(service, "eye").1, .cacheHit)
        XCTAssertEqual(engine.texts, ["eye"])
    }

    func testPrerenderFillsTheCacheOnceAndSkipsWhatIsCached() {
        let engine = StubEngine()
        let service = service(engine)
        service.prerender(["yes", "no", "I", "eye", "yes"], voice: "af_heart", speed: 0.95)
        service.waitForPrerender()
        XCTAssertEqual(service.cache.fileCount, 3, "yes, no, eye: duplicates and I/eye collapse")
        service.prerender(["yes", "no", "I"], voice: "af_heart", speed: 0.95)
        service.waitForPrerender()
        XCTAssertEqual(engine.texts.count, 3)
    }

    // MARK: Voice list and availability

    func testKokoroVoicesAreListedOnlyWhenAvailable() {
        let apple = [VoiceChoice(id: "ava", name: "Ava", language: "en-US", quality: .premium)]
        XCTAssertEqual(VoiceChoice.pickerChoices(apple: apple, availability: .modelNotInstalled), apple)
        XCTAssertEqual(VoiceChoice.pickerChoices(apple: apple, availability: .lowMemory), apple)
        let withKokoro = VoiceChoice.pickerChoices(apple: apple, availability: .available)
        XCTAssertEqual(withKokoro.map(\.id), ["ava", "kokoro:af_heart", "kokoro:af_bella", "kokoro:am_michael"])
        XCTAssertEqual(withKokoro.last?.label, "Michael · US · Kokoro")
    }

    func testKokoroIsNeverTheAutomaticChoiceAndFallsBackToAppleWhenItCannotRun() {
        let apple = [VoiceChoice(id: "ava", name: "Ava", language: "en-US", quality: .premium)]
        let all = apple + VoiceChoice.kokoroChoices(availability: .available)
        XCTAssertEqual(VoiceChoice.best(in: all, locale: "en_US")?.id, "ava")
        XCTAssertEqual(VoiceChoice.resolvedId(saved: "kokoro:af_heart", in: all), "kokoro:af_heart")
        XCTAssertEqual(VoiceChoice.resolvedId(saved: "kokoro:af_heart", in: apple), "ava", "model removed: Apple speaks")
    }

    func testLowMemoryDevicesNeverUseKokoro() {
        XCTAssertEqual(KokoroSupport.availability(physicalMemory: 2_000_000_000, modelInstalled: true), .lowMemory)
        XCTAssertEqual(KokoroSupport.availability(physicalMemory: 3_700_000_000, modelInstalled: false), .modelNotInstalled)
        XCTAssertEqual(KokoroSupport.availability(physicalMemory: 6_000_000_000, modelInstalled: true), .available)
    }

    func testSpeedStaysInRange() {
        XCTAssertEqual(KokoroSupport.speed(forRate: 1.0), 0.95)
        XCTAssertEqual(KokoroSupport.speed(forRate: 5), 1.5)
        XCTAssertEqual(KokoroSupport.speed(forRate: 0.1), 0.5)
    }

    // MARK: Phonemizer

    func testPhonemizerUsesTheLexiconAndRefusesUnknownWords() {
        let phonemizer = KokoroPhonemizer(lexicon: ["i": "ˈI", "want": "wˈɑnt", "more": "mˈɔɹ", "bell": "bˈɛl", "one": "wˈʌn", "twenty": "twˈɛnti"])
        XCTAssertEqual(phonemizer.phonemes(for: "I want more!"), "ˈI wˈɑnt mˈɔɹ!")
        XCTAssertEqual(phonemizer.phonemes(for: "bell's"), "bˈɛlz")
        XCTAssertEqual(phonemizer.phonemes(for: "21"), "twˈɛnti wˈʌn")
        XCTAssertNil(phonemizer.phonemes(for: "zzyzx"), "unknown words fall back to the Apple voice")
        XCTAssertNil(phonemizer.tokens(for: ""))
        XCTAssertEqual(phonemizer.tokens(for: "I")?.count, 2)
    }

    func testBundledLexiconCoversTheBasicVocabulary() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "cmu-lexicon", withExtension: "txt"))
        let phonemizer = try KokoroPhonemizer(lexiconURL: url)
        for phrase in ["I want more", "all done", "help me please", "yes", "no", "Tinker Bell", "20"] {
            XCTAssertNotNil(phonemizer.tokens(for: phrase), phrase)
        }
        for voice in KokoroSupport.voices {
            XCTAssertNotNil(Bundle.main.url(forResource: "kokoro-voice-\(voice.key)", withExtension: "f32"), voice.key)
        }
    }

    // MARK: Real Kokoro (needs the model file; skipped on CI)

    private func installedModelForTesting() throws {
        guard let path = ProcessInfo.processInfo.environment["KOKORO_MODEL_PATH"], FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("Set TEST_RUNNER_KOKORO_MODEL_PATH to run the real Kokoro tests")
        }
        try FileManager.default.createDirectory(at: KokoroModelStore.directory, withIntermediateDirectories: true)
        if !KokoroModelStore.isInstalled {
            try? FileManager.default.removeItem(at: KokoroModelStore.modelURL)
            try FileManager.default.copyItem(atPath: path, toPath: KokoroModelStore.modelURL.path)
        }
    }

    func testRealKokoroSpeaksAndWeMeasureLatency() throws {
        try installedModelForTesting()
        let out = ProcessInfo.processInfo.environment["KOKORO_OUT_DIR"].map { URL(fileURLWithPath: $0) }
        let engine = try XCTUnwrap(KokoroEngine.bundled())
        let cache = SpeechClipCache(directory: dir)
        let service = SpeechClipService(engine: engine, cache: cache, deadline: 30)

        var timings: [String] = []
        func timed(_ text: String) -> (URL, TimeInterval)? {
            let t0 = CACurrentMediaTime()
            let done = expectation(description: text)
            nonisolated(unsafe) var url: URL?
            service.clip(for: text, voice: "af_heart", speed: 0.95) { u, _ in url = u; done.fulfill() }
            wait(for: [done], timeout: 60)
            guard let url else { return nil }
            return (url, CACurrentMediaTime() - t0)
        }
        let cold = try XCTUnwrap(timed("I want more"))
        timings.append("cold (model load + first synth) \(Int(cold.1 * 1000)) ms")
        var warm: [TimeInterval] = []
        for phrase in ["all done", "help me please", "I", "yes", "no", "Tinker Bell"] {
            let r = try XCTUnwrap(timed(phrase), phrase)
            warm.append(r.1)
            if let out { try? FileManager.default.copyItem(at: r.0, to: out.appendingPathComponent("app-kokoro-\(phrase.replacingOccurrences(of: " ", with: "-")).wav")) }
        }
        var cached: [TimeInterval] = []
        for phrase in ["all done", "help me please", "I", "yes", "no", "Tinker Bell"] { cached.append(try XCTUnwrap(timed(phrase)).1) }
        if let out { try? FileManager.default.copyItem(at: cold.0, to: out.appendingPathComponent("app-kokoro-i-want-more.wav")) }
        let warmAvg = warm.reduce(0, +) / Double(warm.count)
        let cachedMax = cached.max() ?? 0
        timings.append("warm miss avg \(Int(warmAvg * 1000)) ms, max \(Int((warm.max() ?? 0) * 1000)) ms")
        timings.append("cached tap max \(String(format: "%.1f", cachedMax * 1000)) ms")
        let metrics = "KOKORO-METRICS " + timings.joined(separator: " | ") + "\nwarm ms: " + warm.map { String(Int($0 * 1000)) }.joined(separator: ",")
        print(metrics)
        if let out { try? metrics.write(to: out.appendingPathComponent("metrics.txt"), atomically: true, encoding: .utf8) }

        let data = try Data(contentsOf: cold.0)
        XCTAssertGreaterThan(data.count, 24_000, "a second of audio or so")
        XCTAssertLessThan(cachedMax, 0.02, "cached clips are served in a few ms")
    }

    func testSpeechPlayerPlaysKokoroOutputEndToEnd() throws {
        try installedModelForTesting()
        let player = SpeechPlayer()
        var voice = BoardImportVoice.default
        voice.engine = KokoroSupport.engineId
        voice.voiceId = "kokoro:af_heart"
        XCTAssertTrue(KokoroRuntime.isSelected(voice))
        player.voiceSettings = voice
        // Pre-render the word (what the board does in the background), then tap it.
        let warmed = expectation(description: "warm")
        try XCTUnwrap(KokoroRuntime.service).clip(for: "help me please", voice: "af_heart", speed: 0.95, deadline: 60) { _, _ in warmed.fulfill() }
        wait(for: [warmed], timeout: 60)
        player.speakText("help me please")
        let log = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("speak.log")
        let deadline = Date().addingTimeInterval(20)
        var text = ""
        while Date() < deadline {
            text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            if text.contains("speak kokoro") { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let line = text.components(separatedBy: "\n").last(where: { $0.contains("speak kokoro") }) ?? "(no kokoro line)"
        XCTAssertTrue(text.contains("speak kokoro"), "Kokoro clip was handed to the player")
        XCTAssertFalse(line.contains("Apple voice"), "last line: \(line)")
        if let out = ProcessInfo.processInfo.environment["KOKORO_OUT_DIR"] {
            try? (line + "\nKOKORO-METRICS-SEE-TEST-LOG\n").write(toFile: out + "/e2e-line.txt", atomically: true, encoding: .utf8)
        }
    }
}
