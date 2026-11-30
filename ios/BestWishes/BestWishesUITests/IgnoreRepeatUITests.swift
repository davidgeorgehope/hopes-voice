import XCTest

/// Settings › Touch › Ignore repeated taps: a quick second tap on the board does nothing.
final class IgnoreRepeatUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Words on the message bar: the bar's identifier reaches each chip's label.
    private func barWords(_ app: XCUIApplication, _ word: String) -> XCUIElementQuery {
        app.descendants(matching: .any)["sentenceStrip"].staticTexts.matching(NSPredicate(format: "label ==[c] %@", word))
    }

    func testAQuickSecondTapIsIgnored() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-UnhideSlug", "go", "-KidMode", "-IgnoreRepeat", "2"]
        app.launch()
        let go = app.descendants(matching: .any)["card-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 20), "no go button")
        go.tap()
        go.tap()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "ignore-repeat-one-word"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(barWords(app, "go").firstMatch.waitForExistence(timeout: 3), "first tap should count")
        XCTAssertEqual(barWords(app, "go").count, 1, "the quick second tap was ignored")
        Thread.sleep(forTimeInterval: 2.2)
        go.tap()
        let counted = expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: barWords(app, "go"))
        wait(for: [counted], timeout: 3)
        app.clearSentenceStrip()
    }

    func testSettingsOffersIgnoreRepeatedTaps() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-OpenSettings"]
        app.launch()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "settings did not open")
        let picker = app.descendants(matching: .any)["settingsIgnoreRepeat"]
        // Starter (and later) settings sit above Touch; keep scrolling until the picker is on screen.
        for _ in 0..<24 where !picker.isHittable { list.swipeUp() }
        XCTAssertTrue(picker.waitForExistence(timeout: 3) && picker.isHittable, "Ignore repeated taps missing")
        var foundHold = false
        for _ in 0..<3 {
            if app.descendants(matching: .any)["settingsHoldToSelectHelp"].exists { foundHold = true; break }
            list.swipeUp()
        }
        if !foundHold {
            let labels = app.staticTexts.allElementsBoundByIndex.prefix(80).map(\.label).joined(separator: " | ")
            XCTFail("Hold to select missing. Visible labels: \(labels)")
        }
        var foundRelease = false
        var foundTry = false
        for _ in 0..<6 {
            if app.descendants(matching: .any)["settingsSelectOnReleaseHelp"].exists { foundRelease = true }
            if app.descendants(matching: .any)["settingsTouchTryIt"].exists { foundTry = true }
            if foundRelease && foundTry { break }
            list.swipeUp()
        }
        XCTAssertTrue(foundRelease, "Select when I lift my finger missing")
        XCTAssertTrue(foundTry, "Try it area missing")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "settings-touch"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
