import XCTest

/// Settings → Home screen → Core words shows a fixed core-word grid; tapping a word talks.
final class CoreWordsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// Never leave the core layout on for the tests that run after this one.
    override func tearDown() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-HomeLayout", "myBoard", "-ClearRecents"]
        app.launch()
        app.terminate()
    }

    /// The core tile for a word: its own button when the board has one, else the core stand-in.
    private func coreTile(_ app: XCUIApplication, _ word: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["card-\(word)", "card-core:\(word)"]))
            .firstMatch
    }

    func testCoreWordHomeTalksAndCanBeTurnedOff() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-HomeLayout", "coreWords", "-KidMode", "-GoHome"]
        app.launch()
        let you = coreTile(app, "you")
        XCTAssertTrue(you.waitForExistence(timeout: 20), "no core word tile for you")
        XCTAssertTrue(app.descendants(matching: .any)["card-want"].exists, "want uses its existing button")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "core-home"
        shot.lifetime = .keepAlways
        add(shot)

        you.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sentenceStrip"].staticTexts["you"].waitForExistence(timeout: 5)
                      || app.staticTexts["you"].exists)
        app.clearSentenceStrip()

        app.terminate()
        app.launchArguments = ["-HomeLayout", "myBoard", "-KidMode", "-GoHome"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["card-car"].waitForExistence(timeout: 20), "back to the family's board")
        XCTAssertFalse(coreTile(app, "you").exists, "core words are off")
    }

    /// The first designed row is I, you, want, more, go, stop. That row must stay together
    /// on every phone and iPad, even when the family's board is set to 3 or 4 columns.
    func testYouStaysOnTheFirstRowWithIAndWant() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-HomeLayout", "coreWords", "-KidMode", "-GoHome"]
        app.launch()
        XCTAssertTrue(coreTile(app, "you").waitForExistence(timeout: 20), "no core word tile for you")
        Thread.sleep(forTimeInterval: 1)
        let first = ["I", "you", "want", "more", "go", "stop"]
        var frames: [String: CGRect] = [:]
        for word in first {
            let ids = [
                "card-\(word)",
                "card-\(word.lowercased())",
                "card-core:\(word)",
                "card-core:\(word.lowercased())",
            ]
            let elements = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier IN %@", ids))
                .allElementsBoundByIndex
            for element in elements {
                let frame = element.frame
                guard !frame.isEmpty else { continue }
                frames[word] = frames[word].map { $0.union(frame) } ?? frame
            }
        }
        XCTAssertEqual(frames.count, 6, "missing first-row tiles: \(first.filter { frames[$0] == nil })")
        let midYs = first.compactMap { frames[$0]?.midY }
        let spread = (midYs.max() ?? 0) - (midYs.min() ?? 0)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "core-home-six-across"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertLessThan(spread, 24, "you wrapped off the first row (midYs=\(midYs))")
        // And they still fit the screen width.
        let window = app.windows.firstMatch.frame
        for word in first {
            let frame = frames[word]!
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 1, "\(word) starts off the left edge")
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 1, "\(word) runs off the right edge")
        }
    }
}
