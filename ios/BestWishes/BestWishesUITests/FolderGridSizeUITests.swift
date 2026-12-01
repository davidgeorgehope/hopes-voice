import XCTest

/// In Edit, the Columns / Rows steppers inside a folder on the default board size that
/// folder only. Home keeps the board size, and the folder keeps its size after a relaunch.
final class FolderGridSizeUITests: XCTestCase {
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

    private func launch(inFolder: Bool) -> XCUIApplication {
        let app = XCUIApplication.hopesVoice()
        var args = ["-ClearImportedBoard", "-CaregiverMode", "-EditMode", "-GridColumns", "3", "-GridRows", "4"]
        if inFolder { args += ["-OpenFolder", "food"] }
        app.launchArguments = args
        app.launch()
        return app
    }

    private func columns(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "gridColumns").firstMatch
    }

    func testFolderGetsItsOwnColumnsAndHomeKeepsTheBoardSize() {
        var app = launch(inFolder: true)
        let scope = app.descendants(matching: .any)["folderGridScope"]
        XCTAssertTrue(scope.waitForExistence(timeout: 20), "inside a folder the grid control should say it sizes this folder")
        let reset = app.buttons["folderGridReset"]
        if reset.exists { reset.tap() }
        XCTAssertEqual(columns(app).value as? String, "3", "a folder starts on the board size")

        app.buttons["gridColumnsPlus"].tap()
        XCTAssertEqual(columns(app).value as? String, "4")
        XCTAssertTrue(reset.waitForExistence(timeout: 4), "a folder with its own size offers Use board size")
        keep(app, "folder-grid-own-size")

        app.buttons["folderHome"].tap()
        XCTAssertFalse(scope.waitForExistence(timeout: 3), "home sizes the whole board, not a folder")
        XCTAssertEqual(columns(app).value as? String, "3", "home keeps the board size")

        app.terminate()
        app = launch(inFolder: true)
        XCTAssertTrue(app.descendants(matching: .any)["folderGridScope"].waitForExistence(timeout: 20))
        XCTAssertEqual(columns(app).value as? String, "4", "the folder size survives a relaunch")

        app.buttons["folderGridReset"].tap()
        XCTAssertEqual(columns(app).value as? String, "3", "Use board size puts the folder back on the board size")
        XCTAssertFalse(app.buttons["folderGridReset"].waitForExistence(timeout: 2))
    }
}
