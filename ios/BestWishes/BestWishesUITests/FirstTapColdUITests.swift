import XCTest

/// The first tap after a cold launch (issue #146). Each round kills the app, launches it, and taps the
/// first two words and the first again as soon as the board exists, with no head start. The app's own latency log
/// (`perf kind=audio` and `kind=tap`, see PerfTrace) then holds one cold value per launch and one warm
/// value; ios/scripts/perf-report.py splits them and ios/scripts/first-tap-check.py judges the gap.
/// Run: PERF_TEST=FirstTapColdUITests ios/scripts/perf-sim.sh SIM PROJECT_DIR OUT_DIR, then first-tap-check.py OUT_DIR/speak.log.
/// Skipped unless HV_PERF_DRIVE=1. HV_PERF_ROUNDS sets the launches.
final class FirstTapColdUITests: XCTestCase {
    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    func testFirstTapAfterColdLaunch() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_PERF_DRIVE"] == "1", "perf drive only")
        let env = ProcessInfo.processInfo.environment
        let rounds = Int(env["HV_PERF_ROUNDS"] ?? "") ?? 6
        let app = XCUIApplication()
        app.launchArguments = ["-KidMode"]
        let words = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'coreWord-' OR identifier BEGINSWITH 'card-'"))
        for round in 1...rounds {
            app.terminate()
            app.launch()
            XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40), "no board, round \(round)")
            // First word, second word, first word again: the repeat shows what the same route costs once warm.
            for index in [0, 1, 0] {
                let word = words.element(boundBy: index)
                if word.waitForExistence(timeout: 10), word.isHittable { word.tap() }
                pause(3)
            }
            XCTAssertEqual(app.state, .runningForeground, "app died in round \(round)")
        }
    }
}
