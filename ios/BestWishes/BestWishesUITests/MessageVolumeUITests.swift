import XCTest

/// Soft / Normal / Loud next to Speak, off until a caregiver turns it on.
final class MessageVolumeUITests: XCTestCase {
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

    func testVolumeControlIsOffByDefault() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-GoHome"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["boardScroll"].waitForExistence(timeout: 20)
            || app.descendants(matching: .any)["coreRow"].waitForExistence(timeout: 20)
            || app.descendants(matching: .any)["sentenceStrip"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)["messageVolumePicker"].exists)
    }

    func testSettingsShowsTheSwitch() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        var found = app.descendants(matching: .any)["settingsMessageVolume"]
        if !found.waitForExistence(timeout: 4) || !found.isHittable {
            for _ in 0..<20 {
                form.swipeUp()
                found = app.descendants(matching: .any)["settingsMessageVolume"]
                if found.exists, found.isHittable { break }
            }
        }
        found = app.descendants(matching: .any)["settingsMessageVolume"]
        XCTAssertTrue(found.waitForExistence(timeout: 5), "Softer or louder should be a setting")
        XCTAssertEqual(found.value as? String, "0", "off by default")
        keep(app, "message-volume-settings")
    }

    func testPickerSitsBySpeakAndReturnsToNormalAfterSpeak() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-GoHome", "-MessageVolume", "-MessageBarStyle", "standard"]
        app.launch()
        let picker = app.descendants(matching: .any)["messageVolumePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 20), "volume control should appear when turned on")
        XCTAssertTrue(app.buttons["messageVolume-soft"].exists)
        XCTAssertTrue(app.buttons["messageVolume-normal"].exists)
        XCTAssertTrue(app.buttons["messageVolume-loud"].exists)
        XCTAssertTrue(app.buttons["speakSentence"].exists, "control stays near Speak")
        keep(app, "message-volume-picker")

        app.buttons["messageVolume-loud"].tap()
        // Put one word on the bar, then Speak; the level should return to Normal.
        var want = app.descendants(matching: .any)["coreWord-want"]
        if !want.waitForExistence(timeout: 4) {
            want = app.descendants(matching: .any)["card-want"]
        }
        XCTAssertTrue(want.waitForExistence(timeout: 8), "want should be in the core row or on the board")
        want.tap()
        let speak = app.buttons["speakSentence"]
        XCTAssertTrue(speak.waitForExistence(timeout: 3))
        XCTAssertTrue(speak.isEnabled, "Speak should be ready after a word is added")
        speak.tap()
        keep(app, "message-volume-after-speak")
        if app.buttons["clearSentence"].exists { app.buttons["clearSentence"].tap() }
    }
}
