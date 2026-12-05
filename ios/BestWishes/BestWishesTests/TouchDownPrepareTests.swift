import XCTest
@testable import BestWishes

/// Issue #147: a finger landing on a word gets its voice ready, so the lift only presses play.
final class TouchDownPrepareTests: XCTestCase {
    /// A real MP3 from the bundled starter pack: the codec path the app really uses.
    static func sampleMP3() throws -> Data {
        let url = try XCTUnwrap(Bundle(for: SpeechPlayer.self).url(forResource: "all", withExtension: "mp3", subdirectory: "StarterPack")
            ?? Bundle.main.url(forResource: "all", withExtension: "mp3", subdirectory: "StarterPack"))
        return try Data(contentsOf: url)
    }

    private func makeCache(slugs: [String]) throws -> AssetCache {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-prep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let cache = AssetCache(root: root)
        for slug in slugs {
            try FileManager.default.createDirectory(at: cache.directory(for: slug), withIntermediateDirectories: true)
            try Self.sampleMP3().write(to: cache.audioURL(for: slug))
        }
        return cache
    }

    private func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func card(_ word: String) -> Card { Card(word: word, slug: word, imageURL: "", audioURL: "") }

    func testTouchDownPreparesAPlayerAndTheTapUsesIt() throws {
        let cache = try makeCache(slugs: ["go"])
        let player = SpeechPlayer()
        player.playbackVolume = 0
        player.prepare(card: card("go"), cache: cache)
        waitUntil { player.preparedCount == 1 }
        XCTAssertEqual(player.preparedCount, 1)
        player.speak(card: card("go"), cache: cache, api: APIClient(baseURL: APIClient.unreachableBaseURL))
        waitUntil { player.preparedCount == 0 }
        XCTAssertEqual(player.preparedCount, 0, "the tap takes the prepared player")
        XCTAssertEqual(player.lastSpeechRoute, .cachedFile)
        player.stop()
    }

    func testPreparingTwiceKeepsOnePlayer() throws {
        let cache = try makeCache(slugs: ["go"])
        let player = SpeechPlayer()
        for _ in 0..<5 { player.prepare(card: card("go"), cache: cache) }
        waitUntil { player.preparedCount >= 1 }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(player.preparedCount, 1)
    }

    func testOnlyAFewPlayersAreKept() throws {
        let slugs = (0..<10).map { "w\($0)" }
        let cache = try makeCache(slugs: slugs)
        let player = SpeechPlayer()
        for slug in slugs { player.prepare(card: card(slug), cache: cache) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        XCTAssertLessThanOrEqual(player.preparedCount, 4)
        XCTAssertGreaterThan(player.preparedCount, 0)
    }

    func testNothingIsPreparedWithoutACachedClipOrForTheLonePronoun() throws {
        let cache = try makeCache(slugs: ["I"])
        let player = SpeechPlayer()
        player.prepare(card: card("nothing-cached"), cache: cache)
        player.prepare(card: card("I"), cache: cache) // spoken by the device voice, never its MP3
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(player.preparedCount, 0)
    }

    func testPreparingNeverSpeaks() throws {
        let cache = try makeCache(slugs: ["go"])
        let player = SpeechPlayer()
        player.prepare(card: card("go"), cache: cache)
        waitUntil { player.preparedCount == 1 }
        XCTAssertNil(player.lastSpeechRoute)
        XCTAssertTrue(player.lastSpeakSequence.isEmpty)
    }
}
