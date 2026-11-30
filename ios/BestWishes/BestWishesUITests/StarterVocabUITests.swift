import XCTest

/// Start with a few words, coming soon, then show a few more.
final class StarterVocabUITests: XCTestCase {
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

    /// Core-word home may use a real slug (`my`) or a `core:my` placeholder tile.
    /// On a small phone the later words sit on the next pages, so page the board scroll until one appears.
    private func card(_ app: XCUIApplication, slugs: [String], timeout: TimeInterval) -> XCUIElement {
        let scroll = app.scrollViews["boardScroll"]
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for slug in slugs {
                let el = app.descendants(matching: .any)["card-\(slug)"]
                if el.exists { return el }
            }
            if scroll.exists {
                scroll.swipeUp()
            } else {
                app.swipeUp()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        } while Date() < deadline

        let items = app.descendants(matching: .any)
        let limit = min(items.count, 400)
        var seen: [String] = []
        for i in 0..<limit {
            let id = items.element(boundBy: i).identifier
            if id.contains("card-") || id.hasPrefix("folder-") || id.hasPrefix("coreWord-") || id == "showMoreWords" || id == "boardScroll" {
                seen.append(id)
            }
        }
        XCTFail("expected one of \(slugs.map { "card-\($0)" }); visible ids: \(seen)")
        return app.descendants(matching: .any)["card-\(slugs[0])"]
    }

    func testComingSoonAndShowMore() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-EditMode",
            "-StarterBoard", "aFewWords",
            "-NotReady", "comingSoon",
        ]
        app.launch()

        // This button only appears after the starter has switched home to core words.
        // Do not wait on card-i: that id also lives on My board.
        let more = app.buttons["showMoreWords"]
        XCTAssertTrue(more.waitForExistence(timeout: 25), "caregiver can show a few more words")

        let later = card(app, slugs: ["my", "core:my"], timeout: 16)
        XCTAssertEqual(later.value as? String, "Coming soon")
        keep(app, "starter-few-coming-soon")

        more.tap()
        let revealed = expectation(for: NSPredicate(format: "value != %@", "Coming soon"), evaluatedWith: later)
        _ = XCTWaiter.wait(for: [revealed], timeout: 8)
        XCTAssertNotEqual(later.value as? String, "Coming soon")
        keep(app, "starter-show-more")
    }
}
