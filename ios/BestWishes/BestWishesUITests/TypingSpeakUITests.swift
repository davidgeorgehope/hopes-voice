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

    func testSettingsTypingDefaults() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        // The Typing switches run Letters, Words, Sentences, Punctuation, Big keys from top to
        // bottom. Settings is a lazy form, so check each switch while it is on screen and only
        // scroll down: on a short sheet the first ones leave the tree once Big keys shows.
        let expected: [(id: String, name: String, value: String)] = [
            ("settingsSpeakLetters", "Letters", "0"),
            ("settingsSpeakWords", "Words", "0"),
            ("settingsSpeakSentences", "Each sentence", "1"),
            ("settingsSpeakPunctuation", "Punctuation", "0"),
            ("settingsBigKeys", "Big keys", "1"),
        ]
        for item in expected {
            // Slow, held drags that come back up if a row went past: full swipes could fling past a
            // switch, and a lazy form drops rows that scroll off, so it was never found again (#198).
            let toggle = app.descendants(matching: .any)[item.id]
            app.scrollSettings(to: toggle)
            XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Typing settings should include \(item.name)")
            XCTAssertEqual(toggle.value as? String, item.value, "\(item.name) default")
        }
        keep(app, "typing-settings")
    }

    func testPunctuationKeysAndBigSpeak() {
        let app = XCUIApplication.hopesVoice()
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
        let app = XCUIApplication.hopesVoice()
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
        app.clearSentenceStrip()
    }
}
