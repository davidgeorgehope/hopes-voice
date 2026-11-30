import XCTest

/// Edit → Select → a bar of Hide, Color, Move, Copy, Paste, Delete appears with a count.
final class MultiEditUITests: XCTestCase {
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

    func testSelectAllShowsTheActionBarThenHideOneWord() {
        let app = XCUIApplication.hopesVoice()
        // Unhide car so a previous Hide in this simulator doesn't blank the grid.
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-UnhideSlug", "car"]
        app.launch()
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 20), "should launch into Edit")

        let select = app.buttons["multiEditSelect"]
        XCTAssertTrue(select.waitForExistence(timeout: 5), "Select should sit in the top bar in Edit")
        select.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let all = app.buttons["multiEditSelectAll"]
        XCTAssertTrue(all.waitForExistence(timeout: 3), "the bar should appear in Select")
        all.tap()

        let count = app.staticTexts["multiEditCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 3))
        XCTAssertTrue(count.label.contains("selected"), count.label)
        let selected = Int(count.label.split(separator: " ").first ?? "0") ?? 0
        XCTAssertGreaterThanOrEqual(selected, 2, "Select all should check more than one button")
        keep(app, "multi-edit-bar")

        app.buttons["multiEditSelectNone"].tap()
        let car = app.descendants(matching: .any)["card-car"]
        if car.waitForExistence(timeout: 5) {
            if car.isHittable { car.tap() } else { car.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            XCTAssertEqual(app.staticTexts["multiEditCount"].label, "1 selected")
            app.buttons["multiEditHide"].tap()
            XCTAssertTrue(app.buttons["multiEditUndo"].waitForExistence(timeout: 3), "Hide should offer Undo")
            app.buttons["multiEditUndo"].tap()
        }
    }
}
