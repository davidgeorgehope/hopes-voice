import XCTest

/// The button editor offers an optional meaning for a generated picture.
final class EditorHintUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testMeaningFieldShowsOnlyForAGeneratedPicture() throws {
        let app = XCUIApplication.hopesVoice()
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
        // On a small phone the field sits below the picture choices; on a large iPad a
        // single swipe can miss focus, so scroll until the keyboard is up.
        var focused = false
        for _ in 0..<6 {
            if hint.isHittable { hint.tap() }
            if app.keyboards.firstMatch.waitForExistence(timeout: 1) {
                focused = true
                break
            }
            app.swipeUp()
        }
        XCTAssertTrue(focused, "meaning field should take keyboard focus")
        hint.typeText("a toy car")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "editor-hint"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
