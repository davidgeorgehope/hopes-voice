import XCTest
@testable import BestWishes

/// SpeechPlayer is driven from the main thread (taps) and its own audio queue (players
/// starting, fallbacks after a bad file). Its "what was last spoken" state is written from
/// both, so unguarded Swift strings and arrays there are a memory-safety crash waiting to
/// happen. Run under Thread Sanitizer to see a race; without TSan it can still crash.
final class SpeechThreadSafetyTests: XCTestCase {
    func testSpeechStateSurvivesConcurrentWritersAndReaders() {
        let player = SpeechPlayer()
        player.playbackVolume = 0
        DispatchQueue.concurrentPerform(iterations: 300) { index in
            switch index % 3 {
            case 0: player.speakText("word number \(index) and a longer tail")
            case 1: player.stop()
            default:
                _ = player.lastUtteranceSpeechString
                _ = player.lastSpeechRoute
                _ = player.lastSpeakSequence
                _ = player.lastSpeakAudioURLs
            }
        }
        player.stop()
        XCTAssertNotNil(player.lastUtteranceSpeechString)
    }

    /// tests/shared/cases/speech-stale-token.json (#154): same cases Android SpeechStaleTokenCasesTest checks.
    func testSharedStaleTokenCases() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("tests/shared/cases/speech-stale-token.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let cases = shared["cases"] as! [[String: Any]]
        XCTAssertFalse(cases.isEmpty)

        for item in cases {
            let id = item["id"] as! String
            let events = item["events"] as! [[String: Any]]
            var gate = SpeechTokenGate()
            var tokens: [String: UUID] = [:]
            var spoken: [String] = []

            for ev in events {
                let op = ev["op"] as! String
                switch op {
                case "start_sequence":
                    let seq = ev["seq"] as! String
                    let steps = ev["steps"] as! [String]
                    let (token, started) = gate.startSequence(steps)
                    tokens[seq] = token
                    if let started { spoken.append(started) }
                case "tap":
                    let seq = ev["seq"] as! String
                    let word = ev["word"] as! String
                    let (token, started) = gate.startSequence([word])
                    tokens[seq] = token
                    if let started { spoken.append(started) }
                case "stop":
                    _ = gate.stop()
                case "start_step":
                    let seq = ev["seq"] as! String
                    let word = ev["word"] as! String
                    if let token = tokens[seq], let started = gate.tryStartStep(token: token, word: word) {
                        spoken.append(started)
                    }
                case "complete":
                    let seq = ev["seq"] as! String
                    if let token = tokens[seq], let started = gate.complete(token: token) {
                        spoken.append(started)
                    }
                default:
                    XCTFail("Unknown op \(op) in case \(id)")
                }
            }

            XCTAssertEqual(spoken, item["expected_spoken"] as! [String], "spoken mismatch for \(id)")
            XCTAssertEqual(gate.isPlaying, item["expected_playing"] as! Bool, "playing mismatch for \(id)")
            XCTAssertEqual(gate.pendingCount, item["expected_pending"] as! Int, "pending mismatch for \(id)")
        }
    }

    @MainActor
    func testStoppedSequenceNeverSpeaksStaleStepOrInstallsAudioPlayer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("stale-stop-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let cache = AssetCache(root: root)
        let pack = try XCTUnwrap(Bundle.main.url(forResource: StarterPack.folderName, withExtension: nil))
        var cards: [Card] = []
        for word in ["my", "more", "turn"] {
            let source = pack.appendingPathComponent("\(word).mp3")
            try FileManager.default.createDirectory(at: cache.directory(for: word), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: cache.audioURL(for: word))
            cards.append(Card(word: word, slug: word, imageURL: "", audioURL: ""))
        }
        FileFacts.shared.invalidate()

        let player = SpeechPlayer()
        player.playbackVolume = 0
        let api = APIClient(baseURL: APIClient.unreachableBaseURL)

        // Start a cached-MP3 sequence and immediately stop before the @MainActor Task starts step 0.
        player.speakSequence(cards, cache: cache, api: api)
        player.stop()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(player.hasActiveAudioPlayer, "stopped sequence must never install a stale audioPlayer")

        // Start a device-voice sequence and immediately replace it with speakText.
        let utteranceCards = [
            Card(word: "first", slug: "first-missing", imageURL: "", audioURL: ""),
            Card(word: "second", slug: "second-missing", imageURL: "", audioURL: ""),
        ]
        player.speakSequence(utteranceCards, spokenTexts: ["first", "second"], cache: cache, api: api)
        player.speakText("replacement")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(player.lastUtteranceSpeechString, "replacement", "stale sequence step must not overwrite replacement utterance")
        player.stop()
    }
}

/// The on-device speak log must stay small and must never take the app down when the disk
/// is full or the file can't be written.
final class SpeakTraceFileTests: XCTestCase {
    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("speaktrace-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testLogRotatesInsteadOfGrowingForever() throws {
        let url = tempDir().appendingPathComponent("speak.log")
        let line = String(repeating: "x", count: 1000)
        for _ in 0..<300 { SpeakTrace.append(line, to: url, maxBytes: 64 * 1024) }
        let size = try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        XCTAssertLessThanOrEqual(size, 64 * 1024 + 1100)
        let old = url.appendingPathExtension("1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path), "older lines move to speak.log.1")
        let oldSize = try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: old.path)[.size] as? Int)
        XCTAssertLessThanOrEqual(oldSize, 64 * 1024 + 1100)
    }

    func testUnwritableLogDoesNotCrash() throws {
        let dir = tempDir()
        let url = dir.appendingPathComponent("speak.log")
        // A directory where the file should be: every write fails.
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        SpeakTrace.append("hello", to: url, maxBytes: 1024)
        // A read-only file: opening for writing fails.
        let readOnly = dir.appendingPathComponent("ro.log")
        try Data("old\n".utf8).write(to: readOnly)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: readOnly.path)
        SpeakTrace.append("hello", to: readOnly, maxBytes: 1024)
        XCTAssertTrue(FileManager.default.fileExists(atPath: readOnly.path))
    }
}


/// #189: speaking a message bar with two recordings crashed once (EXC_BAD_ACCESS in
/// objc_msgSend from __NSThreadPerformPerform on the main run loop) right after the second
/// clip's player replaced the first. This drives the real strip path with real bundled MP3s:
/// back-to-back two- and three-clip bars, a new Speak while one is playing, and Stop mid-bar.
/// Run with NSZombieEnabled=YES to turn a freed-player callback into a deterministic failure.
@MainActor
final class SpeechSequenceLifetimeTests: XCTestCase {
    private func clipCache() throws -> (AssetCache, [Card]) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("strip-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let cache = AssetCache(root: root)
        let pack = try XCTUnwrap(Bundle.main.url(forResource: StarterPack.folderName, withExtension: nil))
        var cards: [Card] = []
        for word in ["my", "more", "turn"] {
            let source = pack.appendingPathComponent("\(word).mp3")
            try FileManager.default.createDirectory(at: cache.directory(for: word), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: cache.audioURL(for: word))
            cards.append(Card(word: word, slug: word, imageURL: "", audioURL: ""))
        }
        FileFacts.shared.invalidate()
        return (cache, cards)
    }

    func testBackToBackMultiClipBarsNeverMessageAFreedPlayer() async throws {
        let (cache, cards) = try clipCache()
        let player = SpeechPlayer()
        player.playbackVolume = 0
        let api = APIClient(baseURL: APIClient.unreachableBaseURL)
        for round in 0..<12 {
            let bar = round.isMultiple(of: 3) ? cards : Array(cards.prefix(2))
            player.speakSequence(bar, cache: cache, api: api)
            // Let every clip play out so each hand-off lands on the previous clip's natural end.
            try await Task.sleep(for: .seconds(Double(bar.count) * 0.9 + 0.3))
        }
        for round in 0..<12 {
            player.speakSequence(Array(cards.prefix(2)), cache: cache, api: api)
            // Interrupt at varied points: mid first clip, around the hand-off, mid second clip.
            try await Task.sleep(for: .milliseconds(150 + (round % 6) * 140))
            if round.isMultiple(of: 2) { player.stop() }
        }
        player.stop()
        // Callbacks for every player above are delivered on the main run loop after this.
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(player.lastSpeakSequence, ["my", "more"])
    }
}

