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
