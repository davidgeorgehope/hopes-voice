import XCTest

/// Find a word across folders, then Guide me highlights each button on the way.
final class GuidedSearchUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testSearchFindsAWordInAFolderAndGuideMeWalksThere() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-SeedSearchTree", "-CaregiverMode", "-SearchQuery", "juice"]
        app.launch()

        let hit = app.descendants(matching: .any)["searchHit-juice"]
        XCTAssertTrue(hit.waitForExistence(timeout: 20), "juice should appear in search results")
        hit.tap()
        let path = app.descendants(matching: .any)["searchPath"]
        XCTAssertTrue(path.waitForExistence(timeout: 5), "path should show after tapping a result")
        XCTAssertTrue(path.label.contains("Food"), "path should name the folder: \(path.label)")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "guided-search-juice"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["guideMe"].tap()
        let banner = app.descendants(matching: .any)["searchGuideBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "Guide me starts a walk")
        let food = app.descendants(matching: .any)["folder-food"]
        XCTAssertTrue(food.waitForExistence(timeout: 5), "Food is the next button")
        food.tap()
        let juice = app.descendants(matching: .any)["card-juice"]
        XCTAssertTrue(juice.waitForExistence(timeout: 5), "juice is in Food")
        juice.tap()
        XCTAssertFalse(banner.waitForExistence(timeout: 2), "walk ends when the word is added")
        let strip = app.descendants(matching: .any)["sentenceStrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertTrue(strip.staticTexts["juice"].exists || app.staticTexts["juice"].exists, "juice is on the message bar")
    }

    func testHiddenResultCanBeShownAndKidModeHidesSearch() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-SeedSearchTree", "-CaregiverMode", "-SearchQuery", "daddy"]
        app.launch()
        let hit = app.descendants(matching: .any)["searchHit-daddy"]
        XCTAssertTrue(hit.waitForExistence(timeout: 20), "hidden daddy still appears in results")
        hit.tap()
        let show = app.buttons["showOnBoard"]
        XCTAssertTrue(show.waitForExistence(timeout: 5), "Show on the board is offered")
        show.tap()

        // Kid mode hides the search field unless the caregiver turns it on.
        let kid = XCUIApplication.hopesVoice()
        kid.launchArguments = ["-ClearImportedBoard", "-KidMode"]
        kid.launch()
        XCTAssertFalse(kid.textFields["boardSearchField"].waitForExistence(timeout: 3), "kid mode hides search by default")
    }
}
