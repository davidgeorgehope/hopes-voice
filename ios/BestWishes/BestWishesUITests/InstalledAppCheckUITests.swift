import XCTest

/// Drives the copy of Hope's Voice that is already on a device (for example a TestFlight or
/// App Store install) by bundle ID, so the build under test is never replaced. Only taps words
/// and Speak, pulls to refresh, and backgrounds; it never opens editing or settings.
/// Skipped unless HV_INSTALLED_APP_CHECK=1 (set by ios/scripts/testflight-device-check.sh).
final class InstalledAppCheckUITests: XCTestCase {
    private let bundleID = "com.davidgeorgehope.hopesvoice"

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_INSTALLED_APP_CHECK"] == "1",
                          "Only runs from testflight-device-check.sh")
        continueAfterFailure = false
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func stayAlive(_ app: XCUIApplication, seconds: Int, _ step: String) {
        for second in 0..<seconds {
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(app.state, .runningForeground, "app died \(second + 1)s into: \(step)")
        }
    }

    private func coldLaunch(_ app: XCUIApplication, _ step: String) {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40), "no board: \(step)")
    }

    func testInstalledAppScenario() {
        let app = XCUIApplication(bundleIdentifier: bundleID)
        coldLaunch(app, "first cold launch")
        stayAlive(app, seconds: 40, "idle after cold launch")
        keep(app, "cold-launch-40s")

        let words = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'coreWord-' OR identifier BEGINSWITH 'card-'"))
        XCTAssertGreaterThan(words.count, 0, "no words on the board")
        for index in 0..<min(words.count, 6) {
            let word = words.element(boundBy: index)
            if word.exists && word.isHittable { word.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        }
        keep(app, "words-tapped")
        let speak = app.buttons["speakSentence"]
        if speak.exists && speak.isHittable { speak.tap() }
        stayAlive(app, seconds: 6, "speak")
        keep(app, "after-speak")

        let board = app.scrollViews["boardScroll"]
        for pull in 1...3 {
            let top = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
            top.press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
            stayAlive(app, seconds: 5, "pull to refresh \(pull)")
        }
        keep(app, "after-refresh")

        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(5))
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "did not come back from background")
        stayAlive(app, seconds: 5, "foreground again")
        keep(app, "after-background")

        for relaunch in 1...3 {
            coldLaunch(app, "relaunch \(relaunch)")
            stayAlive(app, seconds: 15, "relaunch \(relaunch)")
        }
        keep(app, "after-relaunches")
    }
}
