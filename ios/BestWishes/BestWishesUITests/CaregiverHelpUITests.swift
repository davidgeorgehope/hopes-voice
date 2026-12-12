import XCTest

/// First-run is skippable and caregiver-only. Help works from Settings and matches the public guide.
final class CaregiverHelpUITests: XCTestCase {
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

    func testFirstRunChecklistCanBeSkipped() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-ResetHelp", "-CaregiverMode", "-OpenFirstRun"]
        app.launch()
        let list = app.descendants(matching: .any)["firstRunChecklist"]
        XCTAssertTrue(list.waitForExistence(timeout: 20), "first-run checklist should open in caregiver mode")
        XCTAssertTrue(app.descendants(matching: .any)["firstRunItem-addWord"].exists)
        keep(app, "first-run-checklist")
        app.buttons["firstRunSkip"].tap()
        XCTAssertFalse(list.waitForExistence(timeout: 4))
        XCTAssertTrue(
            app.descendants(matching: .any)["boardScroll"].waitForExistence(timeout: 10)
                || app.descendants(matching: .any)["sentenceStrip"].waitForExistence(timeout: 6),
            "skipping the checklist must leave the board usable"
        )
    }

    func testChecklistDoesNotAppearInKidMode() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-ResetHelp", "-KidMode", "-OpenFirstRun"]
        app.launch()
        XCTAssertTrue(
            app.descendants(matching: .any)["boardScroll"].waitForExistence(timeout: 20)
                || app.descendants(matching: .any)["sentenceStrip"].waitForExistence(timeout: 10)
        )
        XCTAssertFalse(app.descendants(matching: .any)["firstRunChecklist"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["caregiverHelp"].exists)
    }

    /// Settings keep the Guided Access steps on their own page, so Settings stays short enough to scroll safely.
    func testSettingsOpensGuidedAccessSteps() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20), "Settings should open")
        let link = app.buttons["settingsGuidedAccess"]
        XCTAssertTrue(app.scrollSettings(to: link, maxDrags: 8), "Keep the board on screen should be near the top of Settings")
        link.tap()
        XCTAssertTrue(app.staticTexts["settingsGuidedAccessStep1"].waitForExistence(timeout: 8), "the steps should open")
        XCTAssertTrue(app.staticTexts["settingsGuidedAccessStep4"].exists, "every step is listed")
        keep(app, "settings-guided-access")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(link.waitForExistence(timeout: 6), "Back returns to Settings")
    }

    func testSettingsOpensOfflineHelp() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-ResetHelp", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        let help = app.buttons["settingsHelp"]
        XCTAssertTrue(help.waitForExistence(timeout: 15), "Help should be at the top of Settings")
        keep(app, "settings-help")
        help.tap()
        let page = app.descendants(matching: .any)["caregiverHelp"]
        XCTAssertTrue(page.waitForExistence(timeout: 8), "Help should open from Settings")
        XCTAssertTrue(app.descendants(matching: .any)["helpTopic-hide"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.descendants(matching: .any)["helpSupportLink"].exists)
        keep(app, "caregiver-help")
        app.buttons["helpDone"].tap()
    }
}
