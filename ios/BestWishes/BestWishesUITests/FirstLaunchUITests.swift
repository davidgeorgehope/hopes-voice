import XCTest

/// App Review 2.1: what a reviewer does on a brand-new install, with no test hooks.
/// Run after `simctl uninstall` so the container is empty (see docs/RELEASE_CHECKLIST.md).
/// No launch arguments and no test board seed: this is the starter board a new install gets.
final class FirstLaunchUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func assertAlive(_ app: XCUIApplication, _ step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.state, .runningForeground, "app is not running after: \(step)", file: file, line: line)
    }

    /// Waits on the clock while checking the app stays up, so a crash a few seconds in still fails.
    private func stayAlive(_ app: XCUIApplication, seconds: Int, _ step: String) {
        for second in 0..<seconds {
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(app.state, .runningForeground, "app died \(second + 1)s into: \(step)")
        }
    }

    /// The caregiver checklist sheet opens over the board once caregiver mode has been used.
    private func skipGettingStarted(_ app: XCUIApplication) {
        let skip = app.buttons["Skip for now"]
        if skip.waitForExistence(timeout: 2) { skip.tap() }
    }

    private func cards(_ app: XCUIApplication) -> XCUIElementQuery {
        // Board words are `card-…`; the sticky core row (shown on a used board) is `coreWord-…`.
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'card-' OR identifier BEGINSWITH 'coreWord-'"
        ))
    }

    func testReviewerFirstSessionStaysUp() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 30), "no board on first launch")
        keep(app, "first-launch")
        skipGettingStarted(app)
        stayAlive(app, seconds: 30, "first launch idle")

        let buttons = cards(app)
        XCTAssertGreaterThan(buttons.count, 0, "the first board should show words")
        for index in 0..<min(8, buttons.count) {
            let card = buttons.element(boundBy: index)
            if card.isHittable { card.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            assertAlive(app, "tap word \(index)")
        }
        let speak = app.buttons["speakSentence"]
        if speak.exists && speak.isHittable { speak.tap() }
        stayAlive(app, seconds: 6, "speak the message bar")
        keep(app, "after-taps")

        // Pull to refresh asks the server whether the board changed (the review session did this or relaunched).
        let board = app.scrollViews["boardScroll"]
        for pull in 0..<3 {
            board.swipeDown()
            stayAlive(app, seconds: 4, "pull to refresh \(pull)")
        }

        let keyboard = app.buttons["openKeyboard"]
        if keyboard.exists && keyboard.isHittable {
            keyboard.tap()
            if app.buttons["key-h"].waitForExistence(timeout: 5) {
                app.buttons["key-h"].tap()
                app.buttons["key-i"].tap()
            }
            stayAlive(app, seconds: 3, "keyboard")
            keep(app, "keyboard")
            app.buttons["keyboardClose"].firstMatch.tapIfHittable()
        }

        let lock = app.descendants(matching: .any)["editLock"]
        if lock.exists && lock.isHittable {
            lock.press(forDuration: 3.4)
            stayAlive(app, seconds: 4, "hold to edit")
            keep(app, "hold-to-edit")
            skipGettingStarted(app)
        }

        XCUIDevice.shared.orientation = .landscapeLeft
        stayAlive(app, seconds: 3, "rotate to landscape")
        keep(app, "landscape")
        XCUIDevice.shared.orientation = .portrait
        stayAlive(app, seconds: 2, "rotate back")

        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "app did not come back from the background")
        stayAlive(app, seconds: 5, "back from background")

        // "Crashed after the initial launch": the second cold launch reads what the first one saved.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 30), "no board on second launch")
        stayAlive(app, seconds: 20, "second launch idle")
        keep(app, "second-launch")
        for relaunch in 3...4 {
            app.terminate()
            app.launch()
            XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 30), "no board on launch \(relaunch)")
            stayAlive(app, seconds: 10, "launch \(relaunch) idle")
        }
    }
}

private extension XCUIElement {
    func tapIfHittable() {
        if exists && isHittable { tap() }
    }
}
