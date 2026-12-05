import Foundation
import Testing
import UIKit
@testable import BestWishes

/// FileFacts must answer exactly what the disk would, while asking the disk far less (issue #147).
@Suite(.serialized)
struct FileFactsTests {
    private final class CountingFileManager: FileManager, @unchecked Sendable {
        nonisolated(unsafe) var asked = 0
        override func fileExists(atPath path: String) -> Bool { asked += 1; return super.fileExists(atPath: path) }
    }

    private func tempRoot() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("filefacts-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func repeatedQuestionsReachTheDiskOnce() throws {
        let facts = FileFacts(observeActivation: false)
        let manager = CountingFileManager()
        let file = tempRoot().appendingPathComponent("a.png")
        for _ in 0..<50 { #expect(!facts.fileExists(atPath: file.path, using: manager)) }
        #expect(manager.asked == 1)
    }

    @Test func invalidateMakesTheNextAnswerFresh() throws {
        let facts = FileFacts(observeActivation: false)
        let file = tempRoot().appendingPathComponent("a.png")
        #expect(!facts.fileExists(atPath: file.path))
        try Data("x".utf8).write(to: file)
        #expect(!facts.fileExists(atPath: file.path), "still the remembered answer")
        facts.invalidate()
        #expect(facts.fileExists(atPath: file.path))
        try FileManager.default.removeItem(at: file)
        facts.invalidate()
        #expect(!facts.fileExists(atPath: file.path))
    }

    @Test func savingAPictureThroughTheCacheShowsAtOnce() {
        let cache = AssetCache(root: tempRoot())
        #expect(!cache.hasImage("apple"))
        #expect(!cache.hasRecordedVoice("apple"))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { $0.cgContext.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        #expect(cache.saveLocalImage(image, for: "apple"))
        #expect(cache.hasImage("apple"))
        #expect(cache.isLocalImage("apple"))
        #expect(cache.writeRecordedVoice(Data("voice".utf8), for: "apple"))
        #expect(cache.hasRecordedVoice("apple"))
        cache.removeRecordedVoice(for: "apple")
        #expect(!cache.hasRecordedVoice("apple"))
    }

    @Test func removingAudioAndAssetsShowsAtOnce() throws {
        let cache = AssetCache(root: tempRoot())
        try FileManager.default.createDirectory(at: cache.directory(for: "pear"), withIntermediateDirectories: true)
        try Data("mp3".utf8).write(to: cache.audioURL(for: "pear"))
        FileFacts.shared.invalidate()
        #expect(cache.hasAudio("pear"))
        cache.removeAudio("pear")
        #expect(!cache.hasAudio("pear"))
        try Data("mp3".utf8).write(to: cache.audioURL(for: "pear"))
        FileFacts.shared.invalidate()
        #expect(cache.hasAudio("pear"))
        cache.removeAssets(for: "pear")
        #expect(!cache.hasAudio("pear"))
    }

    @Test func aThumbnailCacheWithFactsFollowsAReplacedPictureAfterTheCacheWrites() throws {
        let cache = AssetCache(root: tempRoot())
        let thumbs = ThumbnailCache(stampFacts: FileFacts.shared)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { $0.cgContext.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        _ = cache.saveLocalImage(image, for: "plum")
        let url = cache.imageURL(for: "plum")
        let first = thumbs.stamp(of: url)
        #expect(first != nil)
        #expect(thumbs.stamp(of: url) == first)
        let bigger = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { $0.cgContext.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        _ = cache.saveLocalImage(bigger, for: "plum")
        #expect(thumbs.stamp(of: url) != first)
    }
}
