import Foundation
import OSLog
import QuartzCore

/// How fast the app answers a touch, measured on the device it runs on (issue #146).
/// Each interaction logs one `perf kind=… ms=…` line into speak.log and an os_signpost interval,
/// so a UI test, Instruments and a log pull all see the same numbers. Cheap enough to stay on:
/// one lock, one clock read, and a main-loop observer that lives for a few passes per interaction.
nonisolated enum PerfTrace {
    private static let signposter = OSSignposter(subsystem: "com.davidgeorgehope.hopesvoice", category: "latency")
    private static let lock = NSLock()
    private static var starts: [String: CFTimeInterval] = [:]
    private static var _results: [String: [Double]] = [:]
    private static var settleWatchers: [String: SettleWatcher] = [:]

    /// Every measured value so far, by kind, in milliseconds. For tests.
    static var results: [String: [Double]] { lock.withLock { _results } }

    static func reset() {
        lock.withLock { starts = [:]; _results = [:]; settleWatchers = [:] }
    }

    /// Start timing `kind` now. A newer begin replaces an older one that never ended.
    static func begin(_ kind: String) {
        let now = CACurrentMediaTime()
        lock.withLock { starts[kind] = now }
    }

    /// Stop timing `kind` and log it. Returns milliseconds, or nil if it was never begun.
    @discardableResult
    static func end(_ kind: String, _ detail: String = "") -> Double? {
        let now = CACurrentMediaTime()
        let began = lock.withLock { starts.removeValue(forKey: kind) }
        guard let began else { return nil }
        return record(kind, ms: (now - began) * 1000, detail)
    }

    @discardableResult
    static func record(_ kind: String, ms: Double, _ detail: String = "") -> Double {
        lock.withLock { _results[kind, default: []].append(ms) }
        signposter.emitEvent("perf", "\(kind, privacy: .public) \(ms, format: .fixed(precision: 1), privacy: .public)ms")
        SpeakTrace.log(String(format: "perf kind=%@ ms=%.1f%@", kind, ms, detail.isEmpty ? "" : " " + detail))
        return ms
    }

    /// Time from now until the main thread has drawn the result of an interaction and gone quiet:
    /// the longest the screen lags a touch. Logs as `kind`. Call on the main thread, at the touch.
    static func settle(_ kind: String) {
        let start = CACurrentMediaTime()
        let watcher = SettleWatcher(kind: kind, start: start)
        lock.withLock { settleWatchers[kind] = watcher }
        watcher.attach()
    }

    fileprivate static func finished(_ watcher: SettleWatcher, ms: Double) {
        lock.withLock { if settleWatchers[watcher.kind] === watcher { settleWatchers[watcher.kind] = nil } }
        record(watcher.kind, ms: ms)
    }

    /// Wall clock since this process was created, to the moment of the call.
    static func sinceProcessStart() -> Double? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        let startDate = Date(timeIntervalSince1970: TimeInterval(started.tv_sec) + TimeInterval(started.tv_usec) / 1_000_000)
        return Date().timeIntervalSince(startDate) * 1000
    }
}

/// Ends at the last main-loop pass that did work, once the loop has been quiet for `quiet` seconds.
nonisolated private final class SettleWatcher: @unchecked Sendable {
    let kind: String
    let start: CFTimeInterval
    private let quiet: CFTimeInterval = 0.12
    private var lastPassEnd: CFTimeInterval
    private var observer: CFRunLoopObserver?
    private var finishedAlready = false

    init(kind: String, start: CFTimeInterval) {
        self.kind = kind
        self.start = start
        self.lastPassEnd = start
    }

    private lazy var passStart: CFTimeInterval = start
    private var beginObserver: CFRunLoopObserver?

    /// Only a pass that did real work moves the end mark: the watcher's own quiet-check timer
    /// wakes the loop too, and must not keep the measurement open.
    func attach() {
        let begin = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.afterWaiting.rawValue, true, Int.min
        ) { [weak self] _, _ in self?.passStart = CACurrentMediaTime() }
        let obs = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, Int.max
        ) { [weak self] _, _ in
            guard let self else { return }
            let now = CACurrentMediaTime()
            if self.passStart > 0, now - self.passStart > 0.0007 { self.lastPassEnd = now }
            self.passStart = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + self.quiet) { [weak self] in self?.checkQuiet() }
        }
        beginObserver = begin
        observer = obs
        CFRunLoopAddObserver(CFRunLoopGetMain(), begin, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), obs, .commonModes)
        // Cover an interaction that never goes quiet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in self?.finish() }
    }

    private func checkQuiet() {
        guard !finishedAlready else { return }
        if CACurrentMediaTime() - lastPassEnd >= quiet * 0.9 { finish() }
    }

    private func finish() {
        guard !finishedAlready else { return }
        finishedAlready = true
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        if let beginObserver { CFRunLoopRemoveObserver(CFRunLoopGetMain(), beginObserver, .commonModes) }
        observer = nil
        beginObserver = nil
        PerfTrace.finished(self, ms: (lastPassEnd - start) * 1000)
    }
}

nonisolated extension PerfTrace {
    private static let launchLock = NSLock()
    private nonisolated(unsafe) static var launchLogged = false

    /// The first screen is about to draw: log process-start-to-here, then the draw itself.
    static func launchAppeared() {
        let first = launchLock.withLock { () -> Bool in defer { launchLogged = true }; return !launchLogged }
        guard first else { return }
        if ProcessInfo.processInfo.arguments.contains("-PerfHangWatch") { watchMainLoopBlocks() }
        if let ms = sinceProcessStart() { record("launch-to-appear", ms: ms) }
        settle("launch-draw")
    }

    /// Test aid, only with `-PerfHangWatch`: logs every main run-loop pass that kept the main thread busy
    /// longer than 16 ms (`kind=block`, a dropped frame at 60 Hz) and marks those over 100 ms as `hang`.
    private static func watchMainLoopBlocks() {
        nonisolated(unsafe) var passStart = CACurrentMediaTime()
        let begin = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.afterWaiting.rawValue, true, Int.min
        ) { _, _ in passStart = CACurrentMediaTime() }
        let end = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, Int.max
        ) { _, _ in
            let ms = (CACurrentMediaTime() - passStart) * 1000
            if ms > 16 { record(ms > 100 ? "hang" : "block", ms: ms) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), begin, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), end, .commonModes)
    }
}

/// Test aid, only with `-PerfBurst <rounds>`: after launch, runs the same taps a child makes in a hurry, through
/// `CardStore.select` (the call every board button makes), 150 to 250 ms apart:
/// first word, second word, first folder, first word inside it, Home, repeated. XCUITest cannot tap that fast
/// (each of its taps costs 0.5 s or more), so this drives the app from inside. Logs `perf burst-done` with the strip.
@MainActor
enum BurstDriver {
    static func runIfRequested(_ store: CardStore) async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-PerfBurst") else { return }
        let rounds = args.indices.contains(i + 1) ? Int(args[i + 1]) ?? 6 : 6
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        let gaps: [Double] = [0.20, 0.15, 0.25, 0.18, 0.22]
        var step = 0
        func nextGap() -> UInt64 { defer { step += 1 }; return UInt64(gaps[step % gaps.count] * 1_000_000_000) }
        func press(_ item: BoardItem?) async {
            guard let item else { return }
            if case .word(let card) = item { store.touchDown(on: card) }
            try? await Task.sleep(nanoseconds: 60_000_000)
            store.select(item)
            try? await Task.sleep(nanoseconds: nextGap())
        }
        SpeakTrace.log("perf burst-start")
        let frames = FrameCounter()
        frames.start()
        for _ in 0..<rounds {
            let words = store.currentItems.filter { if case .word = $0 { return true } else { return false } }
            let folder = store.currentItems.first { if case .folder = $0 { return true } else { return false } }
            await press(words.first)
            await press(words.dropFirst().first)
            await press(folder)
            let inner = store.currentItems.first { if case .word = $0 { return true } else { return false } }
            await press(inner)
            store.goHome()
            try? await Task.sleep(nanoseconds: nextGap())
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let strip = store.strip.chips.map { store.chipLabel($0) }.joined(separator: "|")
        let frameSummary = frames.stop()
        SpeakTrace.log("perf burst-frames \(frameSummary)")
        SpeakTrace.log("perf burst-filefacts \(FileFacts.shared.counters)")
        SpeakTrace.log("perf burst-done rounds=\(rounds) path=\(store.folderPath.count) strip=\(strip)")
    }
}

/// Counts frames the screen missed while it runs: every gap between display-link ticks longer than one frame.
@MainActor
private final class FrameCounter: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var expected: CFTimeInterval = 1.0 / 60
    private var frames = 0, lost = 0
    private var worst: CFTimeInterval = 0
    private var started: CFTimeInterval = 0

    func start() {
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        started = CACurrentMediaTime()
    }

    @objc private func tick(_ link: CADisplayLink) {
        expected = link.targetTimestamp - link.timestamp
        if last > 0 {
            let gap = link.timestamp - last
            let missed = Int((gap / expected).rounded()) - 1
            if missed > 0 { lost += missed; worst = max(worst, gap) }
        }
        last = link.timestamp
        frames += 1
    }

    func stop() -> String {
        link?.invalidate()
        let seconds = CACurrentMediaTime() - started
        return String(format: "seconds=%.1f drawn=%d lost=%d worstgapms=%.0f", seconds, frames, lost, worst * 1000)
    }
}
