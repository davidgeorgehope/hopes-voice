import XCTest

/// Caregiver Settings: pick a device voice, try it, and choose whether buttons use it.
final class VoiceSettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testVoicePickerAndTryIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-OpenSettings"]
        app.launch()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "settings did not open")
        let tryIt = app.buttons["settingsVoiceTry"]
        for _ in 0..<10 where !tryIt.isHittable { list.swipeUp() }
        XCTAssertTrue(tryIt.isHittable, "Try it button missing")
        let picker = app.descendants(matching: .any)["settingsVoicePicker"]
        XCTAssertTrue(picker.exists, "device voice picker missing")
        XCTAssertFalse(picker.label.isEmpty)
        XCTAssertTrue(app.descendants(matching: .any)["settingsButtonVoice"].exists)
        tryIt.tap()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "voice-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
