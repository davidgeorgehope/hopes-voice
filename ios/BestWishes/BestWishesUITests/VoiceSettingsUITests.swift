import XCTest

/// Caregiver Settings: pick a device voice, try it, and choose whether buttons use it.
final class VoiceSettingsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testVoicePickerAndTryIt() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-OpenSettings"]
        app.launch()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "settings did not open")
        let buttonVoice = app.descendants(matching: .any)["settingsButtonVoice"]
        for _ in 0..<20 where !buttonVoice.waitForExistence(timeout: 0.6) || !buttonVoice.isHittable { list.swipeUp() }
        XCTAssertTrue(buttonVoice.waitForExistence(timeout: 3) && buttonVoice.isHittable, "'Buttons speak with' missing")
        // Rows below the fold aren't built until they scroll in, so scroll to the picker
        // rather than by a fixed distance (the list grows as settings are added).
        let picker = app.descendants(matching: .any)["settingsVoicePicker"]
        for _ in 0..<12 where !picker.waitForExistence(timeout: 0.6) || !picker.isHittable {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
        XCTAssertTrue(picker.exists, "device voice picker missing")
        XCTAssertFalse(picker.label.isEmpty)
        let tryIt = app.descendants(matching: .any)["settingsVoiceTry"]
        for _ in 0..<10 where !tryIt.waitForExistence(timeout: 0.6) || !tryIt.isHittable { list.swipeUp() }
        XCTAssertTrue(tryIt.waitForExistence(timeout: 3) && tryIt.isHittable, "Try it button missing")
        tryIt.tap()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "voice-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
