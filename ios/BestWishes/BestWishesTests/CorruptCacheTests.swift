import XCTest
@testable import BestWishes

/// A saved file that no longer decodes (cut short by a crash, or written by another app
/// version) must never crash the app, and must not be silently thrown away: the app falls back
/// to defaults and keeps the unreadable bytes beside it so a family's work can be recovered.
final class CorruptCacheTests: XCTestCase {
    private func makeCache() -> AssetCache {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("corrupt-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return AssetCache(root: root)
    }

    func testUnreadableLabelsFallBackAndKeepACopy() throws {
        let cache = makeCache()
        let url = cache.labelsFileURL(for: .child1)
        let garbage = Data("{\"cat\": \"kitty\", \"dog\":".utf8) // cut off mid-write
        try garbage.write(to: url)

        XCTAssertEqual(cache.loadLabelOverlays(for: .child1), [:])
        let aside = url.appendingPathExtension("unreadable")
        XCTAssertEqual(try Data(contentsOf: aside), garbage, "the unreadable file is kept, byte for byte")

        // Saving new labels must not touch the kept copy.
        cache.saveLabelOverlays(["cat": "kitty"], for: .child1)
        XCTAssertEqual(cache.loadLabelOverlays(for: .child1), ["cat": "kitty"])
        XCTAssertEqual(try Data(contentsOf: aside), garbage)
    }

    func testEveryProfileFileSurvivesGarbage() throws {
        let cache = makeCache()
        let urls = [
            cache.positionsFileURL(for: .child1),
            cache.labelsFileURL(for: .child1),
            cache.messageBarFileURL(for: .child1),
            cache.recentsFileURL(for: .child1),
            cache.messageHistoryFileURL(for: .child1),
            cache.pendingPicturesFileURL,
        ]
        for url in urls { try Data([0xFF, 0x00, 0x7B]).write(to: url) }
        XCTAssertEqual(cache.loadPositionOverlays(for: .child1).count, 0)
        XCTAssertEqual(cache.loadLabelOverlays(for: .child1).count, 0)
        XCTAssertEqual(cache.loadMessageBarSettings(for: .child1), .default)
        XCTAssertEqual(cache.loadRecents(for: .child1), [])
        XCTAssertEqual(cache.loadMessageHistory(for: .child1).count, 0)
        XCTAssertEqual(cache.loadPendingPictures().count, 0)
        XCTAssertNil(cache.loadBoard(folderId: nil))
        _ = cache.loadProfileSettings(for: .child1)
        for url in urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.appendingPathExtension("unreadable").path), url.lastPathComponent)
        }
    }

    func testMissingFileIsNotSetAside() {
        let cache = makeCache()
        XCTAssertEqual(cache.loadLabelOverlays(for: .child1), [:])
        let aside = cache.labelsFileURL(for: .child1).appendingPathExtension("unreadable")
        XCTAssertFalse(FileManager.default.fileExists(atPath: aside.path))
    }
}
