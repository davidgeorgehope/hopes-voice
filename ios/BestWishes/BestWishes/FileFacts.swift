import Foundation
import UIKit

/// Remembers whether a button's picture, MP3 or recorded voice exists, and its picture stamp, so drawing a board
/// does not `stat` the disk once per button, several times, on every rebuild (issue #147).
///
/// Answers are exact because every place that adds, replaces or removes those files calls `invalidate()`
/// (AssetCache writes and removals, downloads, the starter pack copy) and the app calls it again whenever it
/// becomes active. After an invalidate the next question asks the disk, as before.
nonisolated final class FileFacts: @unchecked Sendable {
    static let shared = FileFacts()

    private let lock = NSLock()
    private var present: [String: Bool] = [:]
    private var stamps: [String: String?] = [:]
    private static let limit = 20_000
    private var diskLookups = 0
    private var invalidations = 0
    var counters: String { lock.withLock { "disk=\(diskLookups) invalidations=\(invalidations)" } }

    init(observeActivation: Bool = true) {
        guard observeActivation else { return }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in
            self?.invalidate()
        }
    }

    /// `FileManager.fileExists`, remembered until the next `invalidate()`.
    func fileExists(atPath path: String, using fileManager: FileManager = .default) -> Bool {
        if let known = lock.withLock({ present[path] }) { return known }
        let answer = fileManager.fileExists(atPath: path)
        lock.withLock {
            diskLookups += 1
            if present.count >= Self.limit { present.removeAll() }
            present[path] = answer
        }
        return answer
    }

    /// The `path|mtime|size` stamp from `ThumbnailCache.key`, remembered until the next `invalidate()`.
    func stamp(for url: URL, compute: (URL) -> String?) -> String? {
        let path = url.path
        if let known = lock.withLock({ stamps[path] }) { return known }
        let answer = compute(url)
        lock.withLock {
            diskLookups += 1
            if stamps.count >= Self.limit { stamps.removeAll() }
            stamps[path] = .some(answer)
        }
        return answer
    }

    /// Something under the cache may have changed: ask the disk again from now on.
    func invalidate() {
        lock.withLock { invalidations += 1; present.removeAll(keepingCapacity: true); stamps.removeAll(keepingCapacity: true) }
    }
}
