import XCTest

/// Optional page buttons and page labels on a tall board.
final class BoardPagingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testPageButtonsStayOffByDefault() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["boardScroll"].waitForExistence(timeout: 20) || app.descendants(matching: .any)["coreRow"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)["boardPageButtons"].exists)
        XCTAssertFalse(app.buttons["nextPage"].exists)
    }

    func testPageButtonsMoveOnePage() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = [
            "-ClearImportedBoard",
            "-CaregiverMode",
            "-PageButtons",
            "-ForceRowsPerPage", "1",
        ]
        app.launch()

        let buttons = app.descendants(matching: .any)["boardPageButtons"]
        XCTAssertTrue(buttons.waitForExistence(timeout: 20), "page buttons should appear when the board has more than one page")
        let label = app.descendants(matching: .any)["boardPageLabel"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        XCTAssertTrue((label.label ?? "").contains("page 1 of") || label.label.contains("page 1"), "starts on page 1")

        let previous = app.buttons["previousPage"]
        let next = app.buttons["nextPage"]
        XCTAssertTrue(next.exists)
        XCTAssertTrue(previous.exists)
        // Previous is in the same corner, but disabled on the first page.
        next.tap()
        XCTAssertTrue(label.label.contains("page 2"), "Next should move to page 2")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "page-buttons-page-2"
        shot.lifetime = .keepAlways
        add(shot)

        previous.tap()
        XCTAssertTrue(label.label.contains("page 1"), "Previous should return to page 1")
    }

    func testSettingsShowsPageSwitches() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-CaregiverMode", "-OpenSettings"]
        app.launch()
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        var found = app.descendants(matching: .any)["settingsPageButtons"]
        if !found.waitForExistence(timeout: 6) {
            for _ in 0..<16 {
                form.swipeUp()
                if app.descendants(matching: .any)["settingsPageButtons"].exists { break }
            }
        }
        found = app.descendants(matching: .any)["settingsPageButtons"]
        XCTAssertTrue(found.waitForExistence(timeout: 5), "Page buttons should be a setting")
        XCTAssertTrue(app.descendants(matching: .any)["settingsScrollByPage"].exists, "Scroll by page should be a setting")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "page-buttons-settings"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Creates a synthetic 8x6 imported board with a 4x6 viewport (2 pages).
    private func makeMultiPageImportedBoard() throws -> URL {
        var cells: [[String: Any]] = []
        for row in 0..<8 {
            for col in 0..<6 {
                let id = "r\(row)c\(col)"
                cells.append([
                    "id": id,
                    "row": row,
                    "col": col,
                    "type": "word",
                    "label": "R\(row + 1)C\(col + 1)",
                    "pos": "misc",
                    "bg": "#FFFFFF",
                    "border": "#2B6CB0",
                    "image": ["source": "none"],
                ])
            }
        }
        let doc: [String: Any] = [
            "format": "bestwishes.board/v1",
            "source": "synthetic-test",
            "profile": [
                "displayName": "Pager Test",
                "homeBoard": "home",
                "grid": ["rows": 4, "cols": 6],
                "voice": ["engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0],
                "messageBar": ["enabled": true, "speakOnTap": false, "speakOnBarTap": true, "clearAfterSpeak": false],
                "folderBehavior": ["returnHomeAfterSelection": true],
                "colorScheme": "custom",
                "colors": [:],
                "coreRow": [],
                "background": "#101820",
                "colorMode": "border",
            ],
            "boards": [
                [
                    "id": "home",
                    "title": "Home",
                    "rows": 8,
                    "cols": 6,
                    "cells": cells,
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hv-pager-\(UUID().uuidString).bestwishes.json")
        try data.write(to: url)
        return url
    }

    func testImportedMultiPageBoardScrollsVerticallyAndSupportsPageButtons() throws {
        let boardURL = try makeMultiPageImportedBoard()
        defer { try? FileManager.default.removeItem(at: boardURL) }

        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-KidMode", "-ImportBoard", boardURL.path, "-PageButtons"]
        app.launch()

        let scroll = app.scrollViews["boardScroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 30), "multi-page imported board should render a vertical boardScroll")
        XCTAssertEqual(app.pageIndicators.count, 0, "multi-page imported board should not use a horizontal TabView pager")

        let label = app.descendants(matching: .any)["boardPageLabel"]
        XCTAssertTrue(label.waitForExistence(timeout: 10), "page buttons should appear on an 8-row imported board")
        XCTAssertTrue(label.label.contains("page 1 of 2"), "expected page 1 of 2, got \(label.label)")

        let row0 = app.descendants(matching: .any)["card-r0c0"]
        XCTAssertTrue(row0.waitForExistence(timeout: 10), "row 0 should be on page 1")

        let portraitShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portraitShot.name = "imported-multipage-portrait-p1"
        portraitShot.lifetime = .keepAlways
        add(portraitShot)

        // Vertical swipe up advances to page 2.
        scroll.swipeUp()
        let row4 = app.descendants(matching: .any)["card-r4c0"]
        XCTAssertTrue(row4.waitForExistence(timeout: 10), "swiping up should reveal row 4 on page 2")
        XCTAssertTrue(scroll.frame.intersects(row4.frame), "row 4 should be visible inside boardScroll after vertical swipe")

        // Page buttons still work cleanly without colliding with the vertical ScrollView.
        app.buttons["previousPage"].tap()
        XCTAssertTrue(label.label.contains("page 1"), "Previous should return to page 1, got \(label.label)")
        app.buttons["nextPage"].tap()
        XCTAssertTrue(label.label.contains("page 2"), "Next should move to page 2, got \(label.label)")

        // Clean up imported board for subsequent tests.
        app.terminate()
        let reset = XCUIApplication.hopesVoice()
        reset.launchArguments = ["-ClearImportedBoard"]
        reset.launch()
        reset.terminate()
    }

    func testImportedBoardLandscapeFitsViewportRows() throws {
        let boardURL = try makeMultiPageImportedBoard()
        defer {
            XCUIDevice.shared.orientation = .portrait
            try? FileManager.default.removeItem(at: boardURL)
        }

        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-KidMode", "-ImportBoard", boardURL.path]
        app.launch()

        let scroll = app.scrollViews["boardScroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 30), "boardScroll should appear in landscape")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)

        let landscapeShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscapeShot.name = "imported-4x6-landscape"
        landscapeShot.lifetime = .keepAlways
        add(landscapeShot)

        let scrollFrame = scroll.frame
        // Rows keep a readable button size; rows that do not fit scroll vertically instead of
        // being flattened (#213). Every fully visible row must be whole, and at least two show.
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        var expectedRows = 0
        for row in 0..<4 {
            let cell = app.descendants(matching: .any)["card-r\(row)c0"]
            guard cell.exists, cell.frame.maxY <= scrollFrame.maxY + 2, cell.frame.minY >= scrollFrame.minY - 2 else { break }
            expectedRows += 1
        }
        XCTAssertGreaterThanOrEqual(expectedRows, 2, "at least two readable rows should show in landscape (scroll=\(scrollFrame))")
        if isPad || scrollFrame.height >= 270 {
            XCTAssertEqual(expectedRows, 4, "boards tall enough for 4 readable rows show all viewport rows")
        }
        var rowFrames: [CGRect] = []
        for row in 0..<expectedRows {
            let cell = app.descendants(matching: .any)["card-r\(row)c0"]
            XCTAssertTrue(cell.waitForExistence(timeout: 10), "row \(row) should exist in landscape")
            let f = cell.frame
            XCTAssertTrue(scrollFrame.intersects(f), "row \(row) should be on screen in landscape (cell=\(f), scroll=\(scrollFrame))")
            XCTAssertLessThanOrEqual(f.maxY, scrollFrame.maxY + 2, "row \(row) should not clip below boardScroll (cell=\(f), scroll=\(scrollFrame))")
            if let prev = rowFrames.last {
                XCTAssertGreaterThanOrEqual(f.minY, prev.maxY - 1, "row \(row) overlaps previous row")
            }
            rowFrames.append(f)
            XCTAssertGreaterThanOrEqual(f.height, isPad ? 68 : 54, "row \(row) stays a readable height, not a thin strip (\(f.height) pt)")
        }

        app.terminate()
        let reset = XCUIApplication.hopesVoice()
        reset.launchArguments = ["-ClearImportedBoard"]
        reset.launch()
        reset.terminate()
    }
}
