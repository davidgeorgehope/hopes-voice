import XCTest

/// Caregiver History: a spoken message, replay it onto the bar, save it as a phrase, then clear.
final class HistoryUITests: XCTestCase {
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

    func testHistoryReplaySaveAndClear() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-CaregiverMode",
            "-SeedHistory",
            "-OpenHistory",
        ]
        app.launch()

        let row = app.descendants(matching: .any)["historyItem-00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "history shows the seeded message")
        XCTAssertTrue(app.staticTexts["I want more"].waitForExistence(timeout: 3))
        keep(app, "history-today")

        let save = app.descendants(matching: .any)["historySave-00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        let phrase = app.buttons["Save as a phrase"]
        XCTAssertTrue(phrase.waitForExistence(timeout: 5), "plus offers save as a phrase")
        phrase.tap()

        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["stripChip-0"].waitForExistence(timeout: 8), "the message is back on the bar")
        XCTAssertTrue(app.staticTexts["want"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["more"].exists)
        keep(app, "history-on-bar")

        // Re-open and clear.
        let open = app.buttons["openHistory"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "caregiver can open History")
        open.tap()
        let clear = app.buttons["historyClear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        let confirm = app.buttons["historyClearConfirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertFalse(row.waitForExistence(timeout: 3), "clear removes the list")
        keep(app, "history-cleared")
    }

    func testKidModeHidesHistory() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode"]
        app.launch()
        XCTAssertTrue(app.buttons["openPhrases"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["openHistory"].exists)
    }
}
