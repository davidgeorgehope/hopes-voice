import XCTest

/// Long-press a word on the board for its forms; picking one puts it on the message bar.
final class WordFormsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testLongPressOffersTensesAndAddsThePickedForm() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-UnhideSlug", "go", "-KidMode"]
        app.launch()
        let go = app.descendants(matching: .any)["card-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 20), "no go button")
        go.press(forDuration: 0.8)

        let went = app.buttons["wordForm-went"]
        XCTAssertTrue(went.waitForExistence(timeout: 5), "no word forms after long-press")
        XCTAssertTrue(app.buttons["wordForm-going"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "word-forms-go"
        shot.lifetime = .keepAlways
        add(shot)

        went.tap()
        XCTAssertFalse(app.buttons["wordForm-went"].waitForExistence(timeout: 2), "sheet closes")
        let strip = app.descendants(matching: .any)["sentenceStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertTrue(strip.staticTexts["went"].exists || app.staticTexts["went"].exists, "went is on the message bar")
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "message-bar-went"
        after.lifetime = .keepAlways
        add(after)
        app.clearSentenceStrip()
    }

    /// Hold a word that is already on the message bar to change its form there.
    func testHoldingAWordOnTheBarChangesItsForm() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-UnhideSlug", "go", "-KidMode"]
        app.launch()
        let go = app.descendants(matching: .any)["card-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 20), "no go button")
        go.tap()
        // The chip's picture and label both carry its identifier.
        let chip = app.descendants(matching: .any).matching(identifier: "stripChip-0").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "go is on the bar")
        chip.press(forDuration: 0.8)
        let going = app.buttons["wordForm-going"]
        XCTAssertTrue(going.waitForExistence(timeout: 5), "holding a bar word shows its forms")
        going.tap()
        XCTAssertFalse(going.waitForExistence(timeout: 2), "sheet closes")
        let changed = app.descendants(matching: .any).matching(identifier: "stripChip-0").firstMatch
        XCTAssertTrue(changed.waitForExistence(timeout: 3))
        XCTAssertEqual(changed.label, "going", "the bar word changed in place")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "stripChip-1").firstMatch.exists, "nothing was added")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "bar-go-to-going"
        shot.lifetime = .keepAlways
        add(shot)
        app.clearSentenceStrip()
    }

    /// Preview speaks a form without adding it; Use this puts the last heard form on the bar.
    func testPreviewHearsAFormBeforeAddingIt() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-UnhideSlug", "go", "-KidMode", "-WordFormPreview"]
        app.launch()
        let go = app.descendants(matching: .any)["card-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 20), "no go button")
        go.press(forDuration: 0.8)

        let preview = app.switches["wordFormPreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "no Preview switch")
        XCTAssertEqual(preview.value as? String, "1", "Preview should start on")
        XCTAssertTrue(app.staticTexts["Now"].waitForExistence(timeout: 3), "verbs are grouped by time")
        XCTAssertTrue(app.staticTexts["Before"].exists)
        XCTAssertTrue(app.staticTexts["Later"].exists)

        let went = app.buttons["wordForm-went"]
        XCTAssertTrue(went.waitForExistence(timeout: 5))
        went.tap()
        XCTAssertTrue(went.exists, "Preview keeps the sheet open")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "stripChip-0").firstMatch.exists, "the form is not on the bar yet")

        let use = app.buttons["wordFormUseThis"]
        XCTAssertTrue(use.waitForExistence(timeout: 3), "no Use this")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "word-forms-preview"
        shot.lifetime = .keepAlways
        add(shot)
        use.tap()
        XCTAssertFalse(went.waitForExistence(timeout: 2), "sheet closes after Use this")
        let strip = app.descendants(matching: .any)["sentenceStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertTrue(strip.staticTexts["went"].exists || app.staticTexts["went"].exists, "went is on the message bar")
        app.clearSentenceStrip()
    }
}
