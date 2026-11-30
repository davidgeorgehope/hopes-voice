import XCTest

/// In Edit, Share this folder opens a review. Opening a shared folder file asks to add it
/// without replacing the rest of the board.
final class FolderShareUITests: XCTestCase {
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

    private func writeFixture() throws -> URL {
        let json = """
        {"cards":[{"audio_url":"","image_url":"","slug":"cracker","word":"cracker"}],"createdAt":"2026-11-29T14:00:00Z","folderName":"Snacks","folders":[{"id":"snacks-share","imageURL":null,"memberSlugs":["cracker"],"name":"Snacks","parentId":null}],"format":"hopesvoice.folder/v1","labels":{},"pictureKinds":{},"pictureSHA":{},"pictures":{},"recordingSHA":{},"recordings":{}}
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HopesVoice-Snacks-\(UUID().uuidString).json")
        try Data(json.utf8).write(to: url)
        return url
    }

    func testShareThisFolderOpensAReviewInEdit() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-EditMode", "-OpenFolder", "food", "-OpenShareFolder"]
        app.launch()
        let review = app.descendants(matching: .any)["folderShareReview"]
        XCTAssertTrue(review.waitForExistence(timeout: 20), "Share this folder review should open")
        let name = app.descendants(matching: .any)["folderShareName"]
        XCTAssertTrue(name.waitForExistence(timeout: 6))
        XCTAssertTrue(name.label.contains("Food"), "review should name the open folder: \(name.label)")
        XCTAssertTrue(app.descendants(matching: .any)["folderShareShare"].exists)
        keep(app, "folder-share-review")
        app.buttons["folderShareCancel"].tap()
        XCTAssertFalse(review.waitForExistence(timeout: 3))
    }

    func testShareButtonAppearsWhenEditingAFolder() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-EditMode", "-OpenFolder", "food"]
        app.launch()
        let share = app.buttons["shareFolder"]
        XCTAssertTrue(share.waitForExistence(timeout: 20), "Share this folder should appear in Edit on an open folder")
        keep(app, "folder-share-button")
        share.tap()
        XCTAssertTrue(app.descendants(matching: .any)["folderShareReview"].waitForExistence(timeout: 8))
        app.buttons["folderShareCancel"].tap()
    }

    func testImportAsksBeforeAddingAndLeavesTheRestOfTheBoard() throws {
        let url = try writeFixture()
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-EditMode", "-ImportFolder", url.path]
        app.launch()
        let sheet = app.descendants(matching: .any)["folderShareImport"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 20), "opening a shared folder should ask before adding")
        let title = app.descendants(matching: .any)["folderShareImportTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        XCTAssertTrue(title.label.contains("Snacks"), "preview should name the folder: \(title.label)")
        keep(app, "folder-share-import")
        app.buttons["folderShareAdd"].tap()
        _ = app.descendants(matching: .any)["folderShareImport"].waitForNonExistence(timeout: 8)
        // Folder ids are remapped, and the cell's label is "Snacks folder".
        let snacks = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'folder-' AND label CONTAINS[c] 'Snacks'")
        ).firstMatch
        let board = app.descendants(matching: .any)["boardScroll"]
        _ = board.waitForExistence(timeout: 8)
        var found = snacks.waitForExistence(timeout: 4)
        if !found {
            for _ in 0..<10 {
                board.swipeUp()
                if snacks.exists { found = true; break }
            }
        }
        XCTAssertTrue(found, "Snacks should appear on the board after Add this folder")
        let food = app.descendants(matching: .any)["folder-food"]
        if !food.exists {
            for _ in 0..<6 { board.swipeDown() }
        }
        XCTAssertTrue(food.waitForExistence(timeout: 6) || food.exists, "adding a folder must leave the rest of the board")
        keep(app, "folder-share-added")
    }
}
