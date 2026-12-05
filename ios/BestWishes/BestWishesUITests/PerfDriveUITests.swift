import XCTest

/// Drives the interactions a child does, from a cold launch, so the app's own latency log
/// (`perf kind=…` lines in speak.log, see PerfTrace) has real numbers for each one. It asserts only
/// that the app stays up; ios/scripts/perf-report.py reads the log. Skipped unless HV_PERF_DRIVE=1.
final class PerfDriveUITests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_PERF_DRIVE"] == "1", "perf drive only")
        continueAfterFailure = false
    }

    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    func testFirstTapsAndNavigation() {
        let rounds = Int(ProcessInfo.processInfo.environment["HV_PERF_ROUNDS"] ?? "") ?? 3
        // The default install: starter board, pictures and voices on the device, no network needed.
        let app = ProcessInfo.processInfo.environment["HV_PERF_SEED"] == "legacy" ? XCUIApplication.hopesVoice() : XCUIApplication()
        let large = ProcessInfo.processInfo.environment["HV_PERF_SCENARIO"] == "large"
        if large {
            // Import the family-sized board once (pushed to Documents by perf-device.sh); later launches use the saved copy.
            app.launchArguments = ["-KidMode", "-ImportBoard", "perfboard/perf.bestwishes.json"]
            app.launch()
            XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 60), "no board after import")
            pause(20)
            app.terminate()
            app.launchArguments = ["-KidMode"]
        }
        for round in 1...rounds {
            app.terminate()
            app.launch()
            XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40), "no board, round \(round)")
            pause(2.0)
            let words = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier BEGINSWITH 'coreWord-' OR identifier BEGINSWITH 'card-'"))
            for index in 0..<min(words.count, 4) {
                let word = words.element(boundBy: index)
                if word.exists && word.isHittable { word.tap() }
                pause(1.5)
            }
            let speak = app.buttons["speakSentence"]
            if speak.exists && speak.isHittable { speak.tap() }
            pause(3.0)
            let folders = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'folder-'"))
            for _ in 1...2 {
                guard folders.count > 0 else { break }
                let folder = folders.element(boundBy: 0)
                if folder.exists && folder.isHittable { folder.tap() }
                pause(1.5)
                let inner = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'card-'"))
                if inner.count > 0, inner.element(boundBy: 0).isHittable { inner.element(boundBy: 0).tap() }
                pause(1.5)
                let back = app.buttons["folderBack"]
                if back.exists && back.isHittable { back.tap() }
                pause(1.5)
            }
            let board = app.scrollViews["boardScroll"]
            board.swipeUp(velocity: .fast)
            pause(1.0)
            board.swipeDown(velocity: .fast)
            pause(1.0)
            XCTAssertEqual(app.state, .runningForeground, "app died in round \(round)")
        }
    }
}
