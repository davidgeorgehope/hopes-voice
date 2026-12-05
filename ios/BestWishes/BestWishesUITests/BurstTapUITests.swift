import XCTest

/// Repro for rapid tap bursts (issue #148): first word, second word, a folder, a word inside it, Home,
/// 150 to 250 ms apart, several rounds. XCUITest taps cost 0.5 s or more each, so it cannot go that fast;
/// the app drives the burst itself (`-PerfBurst`, see BurstDriver in PerfTrace.swift) through the same
/// `CardStore.select` call every board button makes. With `-PerfHangWatch` it logs per-tap settle time,
/// main-thread blocks and hangs into Documents/speak.log; `ios/scripts/perf-report.py --burst` judges them
/// and checks the strip. Skipped unless HV_PERF_DRIVE=1.
final class BurstTapUITests: XCTestCase {
    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    func testRapidBurstsStaySnappy() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_PERF_DRIVE"] == "1", "perf drive only")
        let env = ProcessInfo.processInfo.environment
        let rounds = Int(env["HV_PERF_ROUNDS"] ?? "") ?? 6
        let app = XCUIApplication()
        if env["HV_PERF_SCENARIO"] == "large" {
            app.launchArguments = ["-KidMode", "-ImportBoard", "perfboard/perf.bestwishes.json"]
            app.launch()
            XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 60), "no board after import")
            pause(20)
            app.terminate()
        }
        app.launchArguments = ["-KidMode", "-PerfHangWatch", "-PerfBurst", "\(rounds)"]
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40), "no board")
        // 3 s head start, then about 1.6 s per round, then a settle; no UI queries meanwhile, they would load the app.
        pause(3 + Double(rounds) * 2.2 + 6)
        XCTAssertEqual(app.state, .runningForeground, "app died during the burst")
    }
}
