import Foundation
import UIKit

/// Small state files that change on every tap (Recents, the open folder, message history) used to
/// be written, atomically, on the main thread inside the tap: a flash write is 5-30 ms on an iPad.
/// They now go to a background queue. The newest data for a file wins, a read waits for pending
/// writes to land first, and leaving the app flushes everything, so nothing is lost.
nonisolated enum DeferredWrites {
    private static let queue = DispatchQueue(label: "com.davidgeorgehope.hopesvoice.writes", qos: .utility)
    private static let lock = NSLock()
    private static var pending: [URL: Data] = [:]
    private static let observers: [NSObjectProtocol] = {
        [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
         UIApplication.willTerminateNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: nil) { _ in flush() }
        }
    }()

    /// Queue `data` for `url`. Returns at once.
    static func write(_ data: Data, to url: URL) {
        _ = observers
        lock.withLock { pending[url] = data }
        queue.async { drain() }
    }

    /// Wait until everything queued so far is on disk.
    static func flush() {
        queue.sync { drain() }
    }

    private static func drain() {
        let batch = lock.withLock { () -> [URL: Data] in defer { pending = [:] }; return pending }
        for (url, data) in batch {
            do { try data.write(to: url, options: .atomic) } catch {
                print("BestWishes: failed to persist \(url.lastPathComponent): \(error)")
            }
        }
    }
}
