import SwiftUI
import XCTest
@testable import BestWishes

/// The first layout of `ContentView` must not blow the main-thread stack. A Release
/// build on a physical iPhone was crashing immediately on open in
/// `ContentView.boardChrome.getter` while Swift instantiated the combined view type
/// (`EXC_BAD_ACCESS` / `KERN_PROTECTION_FAILURE`, "Could not determine thread index
/// for stack guard region").
final class LaunchLayoutTests: XCTestCase {
    @MainActor
    func testFirstLayoutOfContentViewCompletes() {
        let suite = "bw-launch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = CardStore(
            api: APIClient(baseURL: APIClient.unreachableBaseURL),
            cache: AssetCache(root: root),
            player: SpeechPlayer()
        )
        let view = ContentView(
            store: store,
            mode: CaregiverMode(defaults: defaults),
            profiles: ProfileStore(defaults: defaults),
            grid: GridLayout(defaults: defaults)
        )
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertGreaterThan(host.view.bounds.width, 0)
        XCTAssertGreaterThan(host.view.bounds.height, 0)
        XCTAssertNotNil(host.view.window)
    }
}

/// How much main-thread stack the first draws use. A device gives the main thread 1 MB; the
/// simulator gives it 8 MB, so a view tree that overflows on an iPad can look fine in a
/// simulator. This paints the unused stack with a byte pattern, runs the work, and finds the
/// deepest byte that changed.
enum MainStackProbe {
    private static let pattern: UInt8 = 0xA5

    @inline(never)
    private static func stackPointer() -> UInt {
        var marker = 0
        return withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
    }

    /// Bytes of stack below the caller that `work` touched.
    @inline(never)
    static func bytesUsed(_ work: () -> Void) -> Int {
        let thread = pthread_self()
        let top = UInt(bitPattern: pthread_get_stackaddr_np(thread))
        let bottom = top - UInt(pthread_get_stacksize_np(thread))
        let high = stackPointer() - 8 * 1024
        let low = bottom + 64 * 1024
        precondition(high > low)
        memset(UnsafeMutableRawPointer(bitPattern: low), Int32(pattern), Int(high - low))
        work()
        var cursor = low
        while cursor < high, UnsafePointer<UInt8>(bitPattern: cursor)!.pointee == pattern { cursor += 1 }
        return Int(high - cursor)
    }
}

final class MainStackHeadroomTests: XCTestCase {
    /// A device main thread has 1 MB. Keep the first draw of every layout well under it.
    /// Debug frames are bigger (about 620–690 KB here, against about 370–400 KB in Release,
    /// which is what ships), so Debug gets a looser bound that still leaves headroom.
    #if DEBUG
    static let budget = 800 * 1024
    #else
    static let budget = 512 * 1024
    #endif

    @MainActor
    private func firstDrawStack(width: CGFloat, height: CGFloat, editing: Bool) -> Int {
        let suite = "bw-stack-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = CardStore(
            api: APIClient(baseURL: APIClient.unreachableBaseURL),
            cache: AssetCache(root: root),
            player: SpeechPlayer()
        )
        let mode = CaregiverMode(defaults: defaults)
        if editing { mode.unlockAndEdit() }
        var window: UIWindow?
        let used = MainStackProbe.bytesUsed {
            let host = UIHostingController(rootView: ContentView(
                store: store,
                mode: mode,
                profiles: ProfileStore(defaults: defaults),
                grid: GridLayout(defaults: defaults)
            ))
            let shown = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height))
            shown.rootViewController = host
            shown.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            // Let the first .task seed the starter words and draw them.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))
            host.view.layoutIfNeeded()
            window = shown
        }
        window?.isHidden = true
        return used
    }

    @MainActor
    func testFirstDrawFitsInADeviceMainThreadStack() {
        let layouts: [(String, CGFloat, CGFloat, Bool)] = [
            ("iPhone", 393, 852, false),
            ("iPhone edit", 393, 852, true),
            ("iPad", 1024, 1366, false),
            ("iPad edit", 1024, 1366, true),
            ("iPad landscape", 1366, 1024, false),
            ("iPad landscape edit", 1366, 1024, true),
        ]
        var report: [String] = []
        for (name, width, height, editing) in layouts {
            let used = firstDrawStack(width: width, height: height, editing: editing)
            report.append("\(name): \(used / 1024) KB")
            XCTAssertLessThan(used, Self.budget, "\(name) first draw used \(used / 1024) KB of main-thread stack")
        }
        let summary = XCTAttachment(string: report.joined(separator: "\n"))
        summary.name = "main-thread stack per first draw"
        summary.lifetime = .keepAlways
        add(summary)
        if let path = ProcessInfo.processInfo.environment["HV_STACK_REPORT"] {
            try? report.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}

/// iPadOS 26 ignores UIRequiresFullScreen: every app runs in a window the person can resize,
/// down to small and odd sizes. The board must lay out at any window size without trapping.
final class WindowResizeLayoutTests: XCTestCase {
    @MainActor
    private func sweep(editing: Bool) {
        let suite = "bw-resize-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = CardStore(
            api: APIClient(baseURL: APIClient.unreachableBaseURL),
            cache: AssetCache(root: root),
            player: SpeechPlayer()
        )
        let mode = CaregiverMode(defaults: defaults)
        if editing { mode.unlockAndEdit() }
        let host = UIHostingController(rootView: ContentView(
            store: store,
            mode: mode,
            profiles: ProfileStore(defaults: defaults),
            grid: GridLayout(defaults: defaults)
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 1366))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))

        let widths: [CGFloat] = [1366, 1024, 834, 700, 600, 507, 430, 393, 375, 320, 260, 200, 120, 60, 1]
        let heights: [CGFloat] = [1366, 1024, 900, 700, 600, 500, 400, 320, 250, 180, 120, 60, 1]
        for width in widths {
            for height in heights {
                window.frame = CGRect(x: 0, y: 0, width: width, height: height)
                host.view.frame = window.bounds
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            }
        }
        XCTAssertNotNil(host.view.window)
    }

    @MainActor
    func testBoardLaysOutAtEveryWindowSize() { sweep(editing: false) }

    @MainActor
    func testEditBoardLaysOutAtEveryWindowSize() { sweep(editing: true) }
}
