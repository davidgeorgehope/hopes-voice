import XCTest

/// In-app switch scanning is off until a caregiver turns it on. It also works in kid mode.
final class SwitchScanningUITests: XCTestCase {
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

    private func waitForBoard(_ app: XCUIApplication) {
        XCTAssertTrue(
            app.descendants(matching: .any)["boardScroll"].waitForExistence(timeout: 20)
                || app.descendants(matching: .any)["coreRow"].waitForExistence(timeout: 20)
                || app.descendants(matching: .any)["sentenceStrip"].waitForExistence(timeout: 20)
        )
    }

    func testScanningIsOffByDefault() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-GoHome"]
        app.launch()
        waitForBoard(app)
        XCTAssertFalse(app.descendants(matching: .any)["scanHighlight"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["switchScanSetup"].exists)
    }

    func testSettingsShowsSwitchesAndOpensSetup() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        var found = app.descendants(matching: .any)["settingsSwitchScan"]
        if !found.waitForExistence(timeout: 6) {
            for _ in 0..<16 {
                form.swipeUp()
                if app.descendants(matching: .any)["settingsSwitchScan"].exists { break }
            }
        }
        found = app.descendants(matching: .any)["settingsSwitchScan"]
        XCTAssertTrue(found.waitForExistence(timeout: 5), "Switches should be a setting")
        keep(app, "switch-scan-settings")
        let setup = app.descendants(matching: .any)["settingsScanSetup"]
        if !setup.exists {
            form.swipeUp()
        }
        XCTAssertTrue(setup.waitForExistence(timeout: 4), "Set up switches should be in Settings")
        setup.tap()
        XCTAssertTrue(app.descendants(matching: .any)["switchScanSetup"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Press your switch now"].waitForExistence(timeout: 4)
                      || app.descendants(matching: .any)["scanSetupTitle"].waitForExistence(timeout: 4))
        keep(app, "switch-scan-setup")
        let cancel = app.buttons["scanSetupCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()
    }

    func testStepScanHighlightsInKidMode() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-GoHome", "-SwitchScan", "step"]
        app.launch()
        waitForBoard(app)
        let highlight = app.descendants(matching: .any)["scanHighlight"]
        XCTAssertTrue(highlight.waitForExistence(timeout: 12), "step scan should show a yellow border in kid mode")
        keep(app, "switch-scan-highlight")
    }

    func testOpenSetupHookAndCancel() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenScanSetup"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["switchScanSetup"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["scanSetupTitle"].waitForExistence(timeout: 4))
        keep(app, "switch-scan-setup-hook")
        app.buttons["scanSetupCancel"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["switchScanSetup"].waitForExistence(timeout: 2))
    }
}
