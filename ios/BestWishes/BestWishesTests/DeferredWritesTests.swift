import XCTest
import UIKit
@testable import BestWishes

/// Issue #147: state that changes on every tap is written in the background, never lost, and a
/// read always sees the newest save.
final class DeferredWritesTests: XCTestCase {
    private func tempFile() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bw-dw-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("state.json")
    }

    func testFlushPutsEverythingOnDisk() throws {
        let url = tempFile()
        DeferredWrites.write(Data("one".utf8), to: url)
        DeferredWrites.flush()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "one")
    }

    func testNewestWriteWins() throws {
        let url = tempFile()
        for i in 0..<200 { DeferredWrites.write(Data("v\(i)".utf8), to: url) }
        DeferredWrites.flush()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "v199")
    }

    func testLeavingTheAppFlushes() throws {
        let url = tempFile()
        DeferredWrites.write(Data("saved".utf8), to: url)
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "saved")
    }

    func testARecentsReadSeesTheSaveBeforeIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-dw-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let cache = AssetCache(root: root)
        cache.saveRecents(["apple", "banana"], for: .child1)
        XCTAssertEqual(cache.loadRecents(for: .child1), ["apple", "banana"])
        cache.saveFolderPath(["food"], for: .child1)
        XCTAssertEqual(cache.loadFolderPath(for: .child1), ["food"])
    }

    @MainActor
    func testATapDoesNotWaitForTheDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-dw-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let cache = AssetCache(root: root)
        let player = SpeechPlayer()
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: cache, player: player)
        let card = Card(word: "apple", slug: "apple", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [card], folders: [])
        store.recordSpoken(slugs: ["apple"]) // first use of the queue and the file
        DeferredWrites.flush()
        var worst: TimeInterval = 0
        for _ in 0..<30 {
            let start = CACurrentMediaTime()
            store.recordSpoken(slugs: ["apple"])
            worst = max(worst, CACurrentMediaTime() - start)
        }
        DeferredWrites.flush()
        XCTAssertLessThan(worst, 0.050, "recording a tap must not wait on the disk (worst \(worst * 1000) ms)")
        XCTAssertEqual(cache.loadRecents(for: .child1).first, "apple")
    }
}
