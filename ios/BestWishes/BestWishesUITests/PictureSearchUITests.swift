import XCTest

/// Button editor → Find picture: search the pictures we already have and pick one.
/// Cancels at the end so the shared board is never changed.
final class PictureSearchUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFindAPictureWeAlreadyHave() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode"]
        app.launch()
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20), "no car button")
        car.tap()
        let find = app.buttons["editorFindPicture"]
        XCTAssertTrue(find.waitForExistence(timeout: 10), "no Find picture")
        find.tap()
        let field = app.textFields["pictureSearchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["pictureResult-car"].waitForExistence(timeout: 15), "the word's own picture comes first")
        field.tap()
        field.clearAndType("mo")
        let more = app.buttons["pictureResult-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "search finds 'more'")
        Thread.sleep(forTimeInterval: 1.5)
        keep(app, "picture-search")
        more.tap()
        XCTAssertFalse(field.waitForExistence(timeout: 1) && field.isHittable, "search closes after a pick")
        XCTAssertTrue(app.buttons["editorSave"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        keep(app, "editor-found-picture")
        app.buttons["editorCancel"].tap()
    }
}

private extension XCUIElement {
    func clearAndType(_ text: String) {
        if let current = value as? String, !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
