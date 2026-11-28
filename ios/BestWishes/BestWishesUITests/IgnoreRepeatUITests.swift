import XCTest

/// Settings › Touch › Ignore repeated taps: a quick second tap on the board does nothing.
final class IgnoreRepeatUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func chips(_ app: XCUIApplication) -> Int {
        // A chip's picture and label both carry its identifier; count distinct chips by index.
        (0..<6).filter { app.descendants(matching: .any).matching(identifier: "stripChip-\($0)").firstMatch.exists }.count
    }

    func testAQuickSecondTapIsIgnored() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-UnhideSlug", "go", "-KidMode", "-IgnoreRepeat", "2"]
        app.launch()
        let go = app.descendants(matching: .any)["card-go"]
        XCTAssertTrue(go.waitForExistence(timeout: 20), "no go button")
        go.tap()
        go.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "stripChip-0").firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(chips(app), 1, "the quick second tap was ignored")
        Thread.sleep(forTimeInterval: 2.2)
        go.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "stripChip-1").firstMatch.waitForExistence(timeout: 3), "a tap after the wait counts")
        app.buttons["clearSentence"].tap()
    }

    func testSettingsOffersIgnoreRepeatedTaps() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-OpenSettings"]
        app.launch()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "settings did not open")
        let picker = app.descendants(matching: .any)["settingsIgnoreRepeat"]
        for _ in 0..<10 where !picker.isHittable { list.swipeUp() }
        XCTAssertTrue(picker.isHittable, "Ignore repeated taps missing")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "settings-touch"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
