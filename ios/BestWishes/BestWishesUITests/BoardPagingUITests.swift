import XCTest

/// Optional page buttons and page labels on a tall board.
final class BoardPagingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testPageButtonsStayOffByDefault() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["boardScroll"].waitForExistence(timeout: 20) || app.descendants(matching: .any)["coreRow"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)["boardPageButtons"].exists)
        XCTAssertFalse(app.buttons["nextPage"].exists)
    }

    func testPageButtonsMoveOnePage() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-CaregiverMode",
            "-PageButtons",
            "-ForceRowsPerPage", "1",
        ]
        app.launch()

        let buttons = app.descendants(matching: .any)["boardPageButtons"]
        XCTAssertTrue(buttons.waitForExistence(timeout: 20), "page buttons should appear when the board has more than one page")
        let label = app.descendants(matching: .any)["boardPageLabel"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertTrue((label.label ?? "").contains("page 1 of") || label.label.contains("page 1"), "starts on page 1")

        let previous = app.buttons["previousPage"]
        let next = app.buttons["nextPage"]
        XCTAssertTrue(next.exists)
        XCTAssertTrue(previous.exists)
        // Previous is in the same corner, but disabled on the first page.
        next.tap()
        XCTAssertTrue(label.label.contains("page 2"), "Next should move to page 2")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "page-buttons-page-2"
        shot.lifetime = .keepAlways
        add(shot)

        previous.tap()
        XCTAssertTrue(label.label.contains("page 1"), "Previous should return to page 1")
    }

    func testSettingsShowsPageSwitches() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        var found = app.descendants(matching: .any)["settingsPageButtons"]
        if !found.waitForExistence(timeout: 6) {
            for _ in 0..<16 {
                form.swipeUp()
                if app.descendants(matching: .any)["settingsPageButtons"].exists { break }
            }
        }
        found = app.descendants(matching: .any)["settingsPageButtons"]
        XCTAssertTrue(found.waitForExistence(timeout: 5), "Page buttons should be a setting")
        XCTAssertTrue(app.descendants(matching: .any)["settingsScrollByPage"].exists, "Scroll by page should be a setting")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "page-buttons-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
