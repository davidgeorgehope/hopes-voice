import XCTest
import AVFoundation
@testable import BestWishes

/// Issue #146: the first tap after launch paid one-time audio costs (first AVAudioPlayer, session,
/// voice load; 300-1500 ms on an iPad). The app now spends that time at launch, silently and
/// off the main thread. These tests pin what the warm-up must do and must never do.
final class LaunchWarmUpTests: XCTestCase {
    private func warm(_ player: SpeechPlayer, sample: URL? = nil, timeout: TimeInterval = 15) {
        let done = expectation(description: "warm-up finished")
        player.launchWarmUp(sampleAudio: sample) { done.fulfill() }
        wait(for: [done], timeout: timeout)
    }

    func testWarmUpPreparesTheSessionAndAPlayer() {
        let player = SpeechPlayer()
        warm(player)
        XCTAssertTrue(player.warmedSteps.isSuperset(of: [.session, .player]), "warmed: \(player.warmedSteps)")
    }

    func testWarmUpNeverSpeaksOrLooksLikeATap() {
        PerfTrace.reset()
        let player = SpeechPlayer()
        warm(player)
        XCTAssertNil(player.lastSpeechRoute, "warm-up must not count as a spoken message")
        XCTAssertTrue(player.lastSpeakSequence.isEmpty)
        XCTAssertNil(player.lastUtteranceSpeechString)
        XCTAssertNil(PerfTrace.results["audio"], "warm-up must not be timed as a tap")
    }

    func testWarmUpSoundIsSilent() throws {
        XCTAssertEqual(SpeechPlayer.warmUpVolume, 0)
        let wav = SpeechPlayer.silentWarmUpWAV
        XCTAssertGreaterThan(wav.count, 44)
        XCTAssertTrue(wav.dropFirst(44).allSatisfy { $0 == 0 }, "every sample must be zero")
        let probe = try AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue)
        XCTAssertGreaterThan(probe.duration, 0.01)
    }

    func testWarmUpRunsOnceNoMatterHowOftenItIsAsked() {
        let player = SpeechPlayer()
        warm(player)
        warm(player)
        XCTAssertEqual(player.launchWarmUpRuns, 1)
    }

    func testWarmUpWithARealSampleFileStillSilent() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("warm-\(UUID().uuidString).mp3")
        try TouchDownPrepareTests.sampleMP3().write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let player = SpeechPlayer()
        warm(player, sample: url)
        XCTAssertTrue(player.warmedSteps.contains(.player))
        XCTAssertNil(player.lastSpeechRoute)
    }

    func testTapsDuringWarmUpAreSafe() {
        let player = SpeechPlayer()
        player.playbackVolume = 0
        let done = expectation(description: "warm-up finished")
        player.launchWarmUp { done.fulfill() }
        DispatchQueue.concurrentPerform(iterations: 200) { index in
            switch index % 3 {
            case 0: player.speakText("word \(index)")
            case 1: player.stop()
            default: _ = player.warmedSteps
            }
        }
        wait(for: [done], timeout: 15)
        player.stop()
    }

    func testATapDuringTheVoiceWarmUpIsSpokenAndNotQueuedBehindIt() {
        let player = SpeechPlayer()
        player.playbackVolume = 0
        let done = expectation(description: "warm-up finished")
        player.launchWarmUp { done.fulfill() }
        player.speakText("go now")
        wait(for: [done], timeout: 15)
        XCTAssertEqual(player.lastUtteranceSpeechString, "go now", "the tap's words, not the warm-up word")
        XCTAssertEqual(player.lastSpeechRoute, .deviceUtterance)
        player.stop()
    }

    @MainActor
    func testStartingTheBoardWarmsTheSpeechPlayer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-warm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let player = SpeechPlayer()
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: player)
        store.seedLocalBoard(cards: [Card(word: "go", slug: "go", imageURL: "", audioURL: "")], folders: [])
        await store.bootstrap()
        let deadline = Date().addingTimeInterval(15)
        while !player.warmedSteps.contains(.player), Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(player.warmedSteps.isSuperset(of: [.session, .player]))
    }
}
