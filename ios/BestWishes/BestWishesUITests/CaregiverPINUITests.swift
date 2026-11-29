import XCTest

/// Optional caregiver PIN, kid-mode chrome switches, and return-to-kid-mode.
final class CaregiverPINUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testSettingsShowsKidModeSwitches() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()

        let keyboardSwitch = app.descendants(matching: .any)["settingsKidKeyboard"]
        XCTAssertTrue(keyboardSwitch.waitForExistence(timeout: 20), "the Kid mode section should be at the top of Settings")
        for ident in [
            "settingsKidKeyboard",
            "settingsKidPhrases",
            "settingsKidHistorySearch",
            "settingsKidHome",
            "settingsKidSettingsAccess",
        ] {
            XCTAssertTrue(
                app.descendants(matching: .any)[ident].exists,
                "\(ident) should be one of the five big switches"
            )
        }
        XCTAssertTrue(app.buttons["settingsAddPIN"].exists, "Add a PIN should be offered when none is set")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "caregiver-kid-mode-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testCaregiverIndicatorIsVisible() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode"]
        app.launch()
        let indicator = app.descendants(matching: .any)["caregiverIndicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 20), "caregiver mode should show a clear Caregiver mark")
        XCTAssertTrue(app.buttons["boardSettings"].exists)
        XCTAssertTrue(app.buttons["openHistory"].exists)
    }

    func testEverythingOffHidesExtraKidChrome() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-KidMode",
            "-KidShowsKeyboard", "0",
            "-KidShowsPhrases", "0",
            "-KidShowsHistorySearch", "0",
            "-KidShowsHome", "0",
            "-KidShowsSettingsAccess", "0",
        ]
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["sentenceStrip"].waitForExistence(timeout: 20), "the message bar stays")
        XCTAssertTrue(app.buttons["speakSentence"].exists, "Speak stays on the message bar")
        XCTAssertFalse(app.buttons["openKeyboard"].exists)
        XCTAssertFalse(app.buttons["openPhrases"].exists)
        XCTAssertFalse(app.buttons["openHistory"].exists)
        XCTAssertFalse(app.buttons["folderHome"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["editLock"].exists)
        XCTAssertFalse(app.buttons["boardSettings"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["caregiverIndicator"].exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "kid-mode-board-and-bar-only"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testHistoryAppearsInKidModeWhenTurnedOn() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-KidMode",
            "-KidShowsHistorySearch", "1",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["openPhrases"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["openHistory"].exists, "History is available in kid mode when that switch is on")
        XCTAssertTrue(app.descendants(matching: .any)["boardSearchField"].exists, "Search comes with History")
    }

    func testPINPadUnlocksCaregiverTools() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-SetCaregiverPIN", "1234"]
        app.launch()

        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 20), "the hold-to-edit button stays in kid mode by default")
        lock.press(forDuration: 2.2)

        XCTAssertTrue(app.descendants(matching: .any)["pinPad"].waitForExistence(timeout: 5), "a PIN pad should open after the hold")
        XCTAssertFalse(app.buttons["doneEditing"].exists)
        enterPIN(app, "1111")
        XCTAssertTrue(app.descendants(matching: .any)["pinPadStatus"].waitForExistence(timeout: 3), "a wrong PIN is explained")
        enterPIN(app, "1234")

        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 5), "the right PIN unlocks caregiver tools")
        XCTAssertTrue(app.descendants(matching: .any)["caregiverIndicator"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["pinPad"].exists)

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "caregiver-pin-unlocked"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testForgotPINUnlocksWithoutTheDigits() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-KidMode",
            "-SetCaregiverPIN", "1234",
            "-ForgotPINSucceeds",
        ]
        app.launch()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 20))
        lock.press(forDuration: 2.2)
        XCTAssertTrue(app.buttons["pinForgot"].waitForExistence(timeout: 5))
        app.buttons["pinForgot"].tap()
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 5), "Forgot PIN with a successful device unlock opens caregiver tools")
        XCTAssertTrue(app.descendants(matching: .any)["caregiverIndicator"].exists)
    }

    func testAutoLockReturnsToKidMode() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-CaregiverMode",
            "-AutoLockSeconds", "6",
        ]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["caregiverIndicator"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["boardSettings"].exists)
        // Do not tap the board; wait past the short test interval.
        XCTAssertTrue(
            app.descendants(matching: .any)["editLock"].waitForExistence(timeout: 16),
            "caregiver mode should return to kid mode after a short idle time"
        )
        XCTAssertFalse(app.descendants(matching: .any)["caregiverIndicator"].exists)
        XCTAssertFalse(app.buttons["boardSettings"].exists)
    }

    private func enterPIN(_ app: XCUIApplication, _ pin: String) {
        for digit in pin {
            let key = app.descendants(matching: .any)["pinDigit-\(digit)"].firstMatch
            if !key.waitForExistence(timeout: 2) {
                let byLabel = app.buttons[String(digit)].firstMatch
                XCTAssertTrue(byLabel.waitForExistence(timeout: 2), "PIN key \(digit) should be on the pad")
                byLabel.tap()
                continue
            }
            key.tap()
        }
    }
}
