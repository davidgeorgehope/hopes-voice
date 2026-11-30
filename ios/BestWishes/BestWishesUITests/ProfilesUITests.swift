import XCTest

/// Caregiver can add, duplicate and delete profiles from one list.
final class ProfilesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testProfilesListCanAddAndDuplicate() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenProfiles"]
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["profilesSheet"].waitForExistence(timeout: 20), "Profiles list should open")
        XCTAssertTrue(app.descendants(matching: .any)["profileRow-child1"].exists, "Child 1 is in the list")
        XCTAssertTrue(app.descendants(matching: .any)["profileRow-child2"].exists, "Child 2 is in the list")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "profiles-list"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["addProfile"].tap()
        XCTAssertTrue(app.staticTexts["Child 3"].waitForExistence(timeout: 5), "a new profile is added")

        // Duplicate Child 1 (still in the list).
        let dup = app.buttons["duplicateProfile-child1"]
        XCTAssertTrue(dup.waitForExistence(timeout: 3))
        dup.tap()
        XCTAssertTrue(app.staticTexts["Copy of Child 1"].waitForExistence(timeout: 5), "duplicate keeps a clear name")
    }

    func testKidModeHidesProfiles() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-KidMode"]
        app.launch()
        XCTAssertFalse(app.descendants(matching: .any)["openProfiles"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["profileSwitcher"].exists)
    }
}
