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
