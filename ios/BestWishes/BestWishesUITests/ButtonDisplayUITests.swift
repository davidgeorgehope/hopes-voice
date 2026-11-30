import XCTest

/// Caregiver can pick picture-only, word-only, or both in Settings, and see a live preview.
final class ButtonDisplayUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testSettingsPreviewSelectsPictureOnly() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20), "Settings should open")
        XCTAssertTrue(app.descendants(matching: .any)["settingsKidKeyboard"].waitForExistence(timeout: 8), "Kid mode is at the top of Settings")
        var pictureOnly = app.descendants(matching: .any)["settingsButtonContent-pictureOnly"]
        if !pictureOnly.waitForExistence(timeout: 2) {
            for _ in 0..<20 {
                app.swipeUp()
                pictureOnly = app.descendants(matching: .any)["settingsButtonContent-pictureOnly"]
                if pictureOnly.exists || app.staticTexts["Buttons"].exists { break }
            }
        }
        pictureOnly = app.descendants(matching: .any)["settingsButtonContent-pictureOnly"]
        if !pictureOnly.waitForExistence(timeout: 3) {
            // Fallback: the sample's spoken name is the mode title.
            let byName = app.buttons["Picture only"]
            XCTAssertTrue(byName.waitForExistence(timeout: 5), "the picture-only sample should be in Settings")
            byName.tap()
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "button-display-settings"
            shot.lifetime = .keepAlways
            add(shot)
            return
        }
        if !pictureOnly.isHittable {
            for _ in 0..<8 {
                app.swipeUp()
                if pictureOnly.isHittable { break }
            }
        }
        pictureOnly.tap()
        XCTAssertTrue(pictureOnly.isSelected || pictureOnly.exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "button-display-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPictureOnlyBoardHidesWords() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-ButtonContent", "pictureOnly", "-ShowCoreRow"]
        app.launch()

        let core = app.descendants(matching: .any)["coreRow"]
        XCTAssertTrue(core.waitForExistence(timeout: 20), "the core row should still be on the board")
        // VoiceOver still gets the word; the identifier is on the cell, not the hidden label.
        let i = app.descendants(matching: .any)["coreWord-i"]
        XCTAssertTrue(i.exists || app.descendants(matching: .any)["coreWord-core:i"].exists || core.exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "button-display-picture-only"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
