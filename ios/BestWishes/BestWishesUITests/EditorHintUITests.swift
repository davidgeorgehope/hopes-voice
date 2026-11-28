import XCTest

/// The button editor offers an optional meaning for a generated picture.
final class EditorHintUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testMeaningFieldShowsOnlyForAGeneratedPicture() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode"]
        app.launch()
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20))
        car.tap()
        let newPicture = app.buttons["editorGenerate"]
        XCTAssertTrue(newPicture.waitForExistence(timeout: 5), "editor didn't open")
        XCTAssertFalse(app.textFields["editorHint"].exists, "no meaning field while keeping the picture")
        newPicture.tap()
        let hint = app.textFields["editorHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 3), "meaning field shows for a new picture")
        // On a small phone the field sits below the picture choices.
        app.swipeUp()
        hint.tap()
        hint.typeText("a toy car")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "editor-hint"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
