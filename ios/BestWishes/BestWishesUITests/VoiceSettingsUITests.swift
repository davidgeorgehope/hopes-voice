import XCTest

/// Caregiver Settings: pick a device voice, try it, and choose whether buttons use it.
final class VoiceSettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testVoicePickerAndTryIt() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-OpenSettings"]
        app.launch()
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 15), "settings did not open")
        let buttonVoice = app.descendants(matching: .any)["settingsButtonVoice"]
        // scrollSettings drags slowly and comes back if a row went past, so a full swipe cannot fling
        // past this row and leave it out of the lazy form (#198).
        XCTAssertTrue(app.scrollSettings(to: buttonVoice), "'Buttons speak with' missing")
        // Rows below the fold aren't built until they scroll in, so scroll to the picker
        // rather than by a fixed distance (the list grows as settings are added).
        let picker = app.descendants(matching: .any)["settingsVoicePicker"]
        app.scrollSettings(to: picker)
        XCTAssertTrue(picker.exists, "device voice picker missing")
        XCTAssertFalse(picker.label.isEmpty)
        let tryIt = app.descendants(matching: .any)["settingsVoiceTry"]
        XCTAssertTrue(app.scrollSettings(to: tryIt), "Try it button missing")
        tryIt.tap()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "voice-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
