import XCTest

/// The button editor has one "After this word" menu, including folders with pictures.
final class AfterWordUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testEditorShowsAfterThisWord() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode"]
        app.launch()
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20), "no car button")
        car.tap()
        XCTAssertTrue(app.buttons["editorSave"].waitForExistence(timeout: 8), "editor didn't open")
        let help = app.staticTexts["editorAfterWordHelp"]
        let menu = app.descendants(matching: .any)["editorAfterWord"]
        // Off-screen views still "exist" in a ScrollView; scroll until the menu is on screen.
        for _ in 0..<12 where !menu.exists || !(menu.firstMatch.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(help.waitForExistence(timeout: 3), "After this word should be in the editor")
        XCTAssertTrue(menu.firstMatch.isHittable, "After this word menu should be on screen")
        let hold = app.staticTexts["editorHoldAfterWordHelp"]
        if hold.exists, !hold.isHittable {
            app.swipeUp()
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "editor-after-word"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
