import XCTest

/// A caregiver recording shows a small mark on the button and a Record my voice section in the editor.
final class RecordedVoiceUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testRecordedVoiceMarkAndEditorSection() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-UnhideSlug", "car", "-SetRecordedVoice", "car"]
        app.launch()
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20), "no car button")
        XCTAssertTrue(app.descendants(matching: .any)["recordedVoiceMark"].waitForExistence(timeout: 3), "the button should show a voice mark")
        let boardShot = XCTAttachment(screenshot: app.screenshot())
        boardShot.name = "recorded-voice-mark"
        boardShot.lifetime = .keepAlways
        add(boardShot)

        car.tap()
        XCTAssertTrue(app.buttons["editorSave"].waitForExistence(timeout: 8), "editor didn't open")
        let help = app.staticTexts["editorRecordVoiceHelp"]
        for _ in 0..<8 where !help.exists {
            app.swipeUp()
        }
        // Record is above the picture, so it should already be on screen; swipe down if needed.
        if !help.exists {
            for _ in 0..<6 { app.swipeDown() }
        }
        XCTAssertTrue(help.waitForExistence(timeout: 3), "Record my voice should be in the editor")
        XCTAssertTrue(app.staticTexts["editorRecordPresent"].exists, "the editor should say this button has your voice")
        let editorShot = XCTAttachment(screenshot: app.screenshot())
        editorShot.name = "editor-record-voice"
        editorShot.lifetime = .keepAlways
        add(editorShot)
    }
}
