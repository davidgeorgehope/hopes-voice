import XCTest

/// Speak-as-I-type settings, big Speak / Clear, punctuation keys, and Speak adding words to the bar.
final class TypingSpeakUITests: XCTestCase {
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

    private func scrollTo(_ app: XCUIApplication, id: String) -> XCUIElement {
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        var found = app.descendants(matching: .any)[id]
        if !found.waitForExistence(timeout: 6) {
            for _ in 0..<10 {
                form.swipeUp()
                if app.descendants(matching: .any)[id].exists { break }
            }
        }
        found = app.descendants(matching: .any)[id]
        return found
    }

    func testSettingsTypingDefaults() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        let sentences = scrollTo(app, id: "settingsSpeakSentences")
        XCTAssertTrue(sentences.waitForExistence(timeout: 5), "Typing settings should include Each sentence")
        XCTAssertTrue(app.descendants(matching: .any)["settingsSpeakLetters"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["settingsSpeakWords"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["settingsSpeakPunctuation"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["settingsBigKeys"].exists)
        // Sentence and big keys are on by default; the others are off.
        XCTAssertEqual(sentences.value as? String, "1")
        XCTAssertEqual(app.descendants(matching: .any)["settingsSpeakLetters"].value as? String, "0")
        XCTAssertEqual(app.descendants(matching: .any)["settingsSpeakWords"].value as? String, "0")
        XCTAssertEqual(app.descendants(matching: .any)["settingsSpeakPunctuation"].value as? String, "0")
        XCTAssertEqual(app.descendants(matching: .any)["settingsBigKeys"].value as? String, "1")
        keep(app, "typing-settings")
    }

    func testPunctuationKeysAndBigSpeak() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-GoHome"]
        app.launch()
        let open = app.buttons["openKeyboard"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "no keyboard button in kid mode")
        open.tap()
        XCTAssertTrue(app.buttons["key-w"].waitForExistence(timeout: 5), "keyboard page didn't open")
        XCTAssertTrue(app.buttons["key-period"].exists, "period key")
        XCTAssertTrue(app.buttons["key-comma"].exists, "comma key")
        XCTAssertTrue(app.buttons["key-question"].exists, "question mark key")
        XCTAssertTrue(app.buttons["key-exclamation"].exists, "exclamation key")
        XCTAssertTrue(app.buttons["keyboardSpeak"].exists, "Speak stays visible")
        XCTAssertTrue(app.buttons["keyboardClear"].exists, "Clear stays visible")
        keep(app, "typing-keyboard")
    }

    func testSpeakAddsWordsToTheMessageBar() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode", "-GoHome"]
        app.launch()
        let open = app.buttons["openKeyboard"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        XCTAssertTrue(app.buttons["key-h"].waitForExistence(timeout: 5))
        app.buttons["key-h"].tap()
        app.buttons["key-i"].tap()
        app.buttons["keyboardSpeak"].tap()
        app.buttons["keyboardClose"].tap()
        let strip = app.descendants(matching: .any)["sentenceStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        let hi = app.staticTexts["hi"].exists || app.staticTexts["Hi"].exists || app.staticTexts["HI"].exists
        XCTAssertTrue(hi, "Speak should put the typed word on the message bar")
        keep(app, "typing-speak-on-bar")
        if app.buttons["clearSentence"].exists { app.buttons["clearSentence"].tap() }
    }
}
