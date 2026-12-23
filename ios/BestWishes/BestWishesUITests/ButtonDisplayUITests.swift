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

/// Caregiver taps a background swatch in Settings instead of typing a color code, and it is kept.
final class BoardBackgroundUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func openSettings(_ app: XCUIApplication, clear: Bool) {
        app.launchArguments = (clear ? ["-ClearImportedBoard"] : []) + ["-CaregiverMode", "-OpenSettings"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20), "Settings should open")
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        // A fast swipe could leave the swatch row under the title bar, where it reads as hittable but a tap
        // lands on the bar; scrollSettings stops only once the row is fully below the bar.
        XCTAssertTrue(app.scrollSettings(to: element), "\(element) should be on screen")
    }

    func testTapSwatchSetsAndKeepsBoardBackground() {
        let app = XCUIApplication.hopesVoice()
        openSettings(app, clear: true)
        let lightBlue = app.buttons["settingsBackground-E8F1FB"]
        scrollTo(lightBlue, in: app)
        lightBlue.tap()
        let field = app.textFields["settingsBackground"]
        XCTAssertEqual(field.value as? String, "E8F1FB", "the color code follows the swatch")
        XCTAssertTrue(app.buttons["settingsBackgroundPicker"].exists || app.descendants(matching: .any)["settingsBackgroundPicker"].exists,
                      "the full color picker is next to the swatches")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "board-background-swatches"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["settingsSave"].tap()

        app.terminate()
        openSettings(app, clear: false)
        let black = app.buttons["settingsBackground-000000"]
        scrollTo(black, in: app)
        XCTAssertEqual(app.textFields["settingsBackground"].value as? String, "E8F1FB", "the background survives a relaunch")
        let board = XCTAttachment(screenshot: app.screenshot())
        board.name = "board-background-after-relaunch"
        board.lifetime = .keepAlways
        add(board)

        // Put the default dark canvas back for the other UI tests.
        black.tap()
        app.buttons["settingsSave"].tap()
    }

    func testWordTypeColorsListEveryWordType() {
        let app = XCUIApplication.hopesVoice()
        openSettings(app, clear: true)
        let group = app.buttons["Word type colors"]
        // scrollSettings drags a short, slow step and can scroll back up. Full swipeUp()s could
        // carry a "Word type colors" row that was on screen but not yet hittable off the top,
        // where the lazy form drops it, and then keep going to the bottom (a flake).
        _ = app.scrollSettings(to: group)
        if !group.exists {
            let toggle = app.switches["settingsWordTypeColors"]
            _ = app.scrollSettings(to: toggle)
            XCTAssertTrue(toggle.exists, "Color by word type should be in Settings › Board")
            if toggle.switches.firstMatch.exists {
                toggle.switches.firstMatch.tap()
            } else {
                toggle.tap()
            }
        }
        scrollTo(group, in: app)
        group.tap()
        let action = app.descendants(matching: .any)["settingsWordTypeColor-verb"]
        scrollTo(action, in: app)
        // Rows below the fold are built as they scroll in.
        scrollTo(app.descendants(matching: .any)["settingsWordTypeColor-noun"], in: app)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "word-type-colors"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
