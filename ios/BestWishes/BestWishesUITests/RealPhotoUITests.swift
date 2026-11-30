import XCTest

/// Button editor → Take photo → shutter → framed in the button → Save: three taps.
/// Uses the drawn test camera (-MockCamera) and cancels at the end so the shared board is unchanged.
final class RealPhotoUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTakeAPhotoForAButtonInThreeTaps() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-MockCamera"]
        app.launch()
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20), "no car button")
        car.tap()

        let take = app.buttons["editorTakePhoto"]
        XCTAssertTrue(take.waitForExistence(timeout: 10), "no Take photo")
        XCTAssertTrue(app.buttons["editorChoosePhoto"].exists, "library photos stay available")
        take.tap()                                              // tap 1

        let shutter = app.buttons["cameraShutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 10), "camera did not open")
        keep(app, "camera")
        shutter.tap()                                           // tap 2

        let crop = app.descendants(matching: .any)["editorPhotoCrop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 10), "photo is framed in the button")
        XCTAssertFalse(shutter.exists, "back in the editor")
        let save = app.buttons["editorSave"]
        XCTAssertTrue(save.isEnabled, "tap 3 would save the button")
        keep(app, "editor-photo")

        crop.pinch(withScale: 1.8, velocity: 2)
        Thread.sleep(forTimeInterval: 0.5)
        keep(app, "editor-photo-zoomed")
        app.buttons["editorCancel"].tap()
        XCTAssertTrue(car.waitForExistence(timeout: 10))
    }

    func testCancellingTheCameraKeepsThePicture() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-MockCamera"]
        app.launch()
        let car = app.descendants(matching: .any)["card-car"]
        XCTAssertTrue(car.waitForExistence(timeout: 20))
        car.tap()
        let take = app.buttons["editorTakePhoto"]
        XCTAssertTrue(take.waitForExistence(timeout: 10))
        take.tap()
        let cancel = app.buttons["cameraCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(take.waitForExistence(timeout: 10), "back in the editor")
        XCTAssertFalse(app.descendants(matching: .any)["editorPhotoCrop"].exists, "no photo chosen")
        app.buttons["editorCancel"].tap()
    }
}
