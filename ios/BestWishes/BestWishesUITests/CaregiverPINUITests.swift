import XCTest

/// Optional caregiver PIN, kid-mode chrome switches, and return-to-kid-mode.
final class CaregiverPINUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testSettingsShowsKidModeSwitches() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        // Slow hosted simulators can still be launching when the first query runs (#134).
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "Hope's Voice should be running")

        let keyboardSwitch = app.descendants(matching: .any)["settingsKidKeyboard"]
        XCTAssertTrue(keyboardSwitch.waitForExistence(timeout: 30), "the Kid mode section should be near the top of Settings")
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        for ident in [
            "settingsKidKeyboard",
            "settingsKidPhrases",
            "settingsKidHistorySearch",
            "settingsKidHome",
            "settingsKidSettingsAccess",
        ] {
            var control = app.descendants(matching: .any)[ident]
            if !control.exists || !control.isHittable {
                for _ in 0..<8 {
                    form.swipeUp()
                    control = app.descendants(matching: .any)[ident]
                    if control.exists, control.isHittable { break }
                }
            }
            XCTAssertTrue(
                control.exists,
                "\(ident) should be one of the five big switches"
            )
        }
        // Help at the top of Settings can leave Add a PIN below the fold, and a list only
        // builds rows near the screen. Resolve it like the switches (any element type), then
        // scroll down and, if a swipe overshot, back up, until it is on screen (#134).
        let addPIN = app.descendants(matching: .any)["settingsAddPIN"].firstMatch
        let found = scrollUntilHittable(addPIN, in: form)
        XCTAssertTrue(found, "Add a PIN should be offered when none is set")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "caregiver-kid-mode-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Swipe the form up (then down, in case a swipe went past it) until `element` exists and is
    /// hittable. Waits briefly after each swipe so the list can build the newly visible rows.
    private func scrollUntilHittable(_ element: XCUIElement, in form: XCUIElement) -> Bool {
        if element.waitForExistence(timeout: 3), element.isHittable { return true }
        for direction in [true, false] {
            for _ in 0..<12 {
                if direction { form.swipeUp() } else { form.swipeDown() }
                if element.waitForExistence(timeout: 1.5), element.isHittable { return true }
            }
        }
        return element.waitForExistence(timeout: 5) && element.isHittable
    }

    func testCaregiverIndicatorIsVisible() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode"]
        app.launch()
        let indicator = app.descendants(matching: .any)["caregiverIndicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 20), "caregiver mode should show a clear Caregiver mark")
        XCTAssertTrue(app.buttons["boardSettings"].exists)
        XCTAssertTrue(app.buttons["openHistory"].exists)
    }

    func testEverythingOffHidesExtraKidChrome() {
        let app = XCUIApplication.hopesVoice()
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
        XCTAssertTrue(app.descendants(matching: .any)["sentenceStrip"].exists, "the message bar stays after locking")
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
        let app = XCUIApplication.hopesVoice()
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
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-SetCaregiverPIN", "1234", "-OpenPINPad"]
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["pinPad"].waitForExistence(timeout: 20), "a PIN pad should open when a PIN is set")
        XCTAssertFalse(app.buttons["doneEditing"].exists)
        enterPIN(app, "1111")
        let status = app.descendants(matching: .any)["pinPadStatus"]
        let explained = status.waitForExistence(timeout: 8)
            || app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'Wrong PIN'")).firstMatch.waitForExistence(timeout: 3)
        XCTAssertTrue(explained, "a wrong PIN is explained")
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
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-KidMode",
            "-SetCaregiverPIN", "1234",
            "-ForgotPINSucceeds",
            "-OpenPINPad",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["pinForgot"].waitForExistence(timeout: 20), "Forgot PIN should be on the pad")
        app.buttons["pinForgot"].tap()
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 5), "Forgot PIN with a successful device unlock opens caregiver tools")
        XCTAssertTrue(app.descendants(matching: .any)["caregiverIndicator"].exists)
    }

    func testAutoLockReturnsToKidMode() {
        let app = XCUIApplication.hopesVoice()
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

    /// Rule NoCaregiverUIInUseMode from docs/models/edit.tla (#155): auto-lock must take the
    /// caregiver-only sheets down with it, not leave Profiles or Settings open in kid mode.
    private func assertAutoLockClosesSheet(launch: String, sheet: (XCUIApplication) -> XCUIElement) {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-AutoLockSeconds", "6", launch]
        app.launch()
        XCTAssertTrue(sheet(app).waitForExistence(timeout: 20), "the sheet should open")
        // Touch nothing; the timer ticks every 5 seconds, so the lock lands within about 11 seconds.
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sheet(app))
        wait(for: [gone], timeout: 25)
        XCTAssertFalse(sheet(app).exists, "auto-lock returned to kid mode but left a caregiver sheet open")
    }

    func testAutoLockClosesTheProfilesSheet() {
        assertAutoLockClosesSheet(launch: "-OpenProfiles") { $0.descendants(matching: .any)["profilesSheet"] }
    }

    func testAutoLockClosesTheSettingsSheet() {
        assertAutoLockClosesSheet(launch: "-OpenSettings") { $0.navigationBars["Settings"] }
    }

    private func enterPIN(_ app: XCUIApplication, _ pin: String) {
        let pad = app.descendants(matching: .any)["pinPad"]
        for digit in pin {
            let id = "pinDigit-\(digit)"
            var key = pad.descendants(matching: .any)[id].firstMatch
            if !key.waitForExistence(timeout: 2) {
                key = app.descendants(matching: .any)[id].firstMatch
            }
            if !key.waitForExistence(timeout: 1) {
                key = app.buttons[String(digit)].firstMatch
            }
            XCTAssertTrue(key.waitForExistence(timeout: 2), "PIN key \(digit) should be on the pad")
            key.tap()
        }
    }
}
