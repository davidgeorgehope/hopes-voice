import XCTest

/// The behavior gate for speed work: a fixed script of what a child and a caregiver do, with a
/// screenshot after every step (named, kept in the result bundle) and the app's spoken-output
/// log. ios/scripts/behavior-gate.sh runs it, pulls speak.log, and ios/scripts/behavior-compare.sh
/// diffs a "before" run against an "after" run: spoken strings must match exactly and every
/// screenshot must be pixel-identical. Speed changes may not change either.
/// Skipped unless HV_BEHAVIOR_GATE=1.
final class BehaviorGateUITests: XCTestCase {
    private var step = 0

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_BEHAVIOR_GATE"] == "1", "behavior gate only")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// Every scripted test starts from the same board, whatever ran before it.
    private func resetBoard() {
        let app = XCUIApplication()
        app.launchArguments = ["-ClearImportedBoard"]
        app.launch()
        pause(2)
        app.terminate()
    }

    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    private func shot(_ name: String) {
        pause(0.8) // let every animation and thumbnail land
        step += 1
        let screenshot = XCUIScreen.main.screenshot()
        // The simulator shares the Mac's disk: write the PNG where the gate script collects it.
        if let dir = ProcessInfo.processInfo.environment["HV_GATE_OUT"] {
            let test = name.isEmpty ? "x" : String(describing: self.name.split(separator: " ").last ?? "").replacingOccurrences(of: "]", with: "")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(String(format: "%@-%02d-%@.png", test, step, name)))
        }
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = String(format: "%02d-%@", step, name)
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func words(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'coreWord-' OR identifier BEGINSWITH 'card-'"))
    }

    private func tapElement(_ element: XCUIElement, _ what: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "missing \(what)")
        element.tap()
    }

    /// The default install: starter board, offline, fresh container.
    func testStarterBoardScript() {
        resetBoard()
        let app = XCUIApplication()
        app.launchArguments = ["-KidMode"]
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40))
        pause(3)
        shot("cold-launch")
        // Tap four words in order: each highlights, each is spoken, the strip fills in order.
        for slug in ["all", "big", "can", "done"] {
            tapElement(app.descendants(matching: .any)["card-\(slug)"], "word \(slug)")
            pause(1.6)
            shot("tap-word-\(slug)")
        }
        let any = app.descendants(matching: .any)
        if any["speakSentence"].exists {
            any["speakSentence"].tap()
            pause(5)
            shot("after-speak")
            if any["backspaceSentence"].exists { any["backspaceSentence"].tap() }
            pause(0.5)
            shot("after-delete-one")
            if any["clearSentence"].exists { any["clearSentence"].tap() }
            pause(0.5)
            shot("after-clear")
        } else {
            shot("no-speak-button")
        }
        // Scroll and come back.
        let board = app.scrollViews["boardScroll"]
        board.swipeUp(velocity: .slow)
        shot("after-scroll-up")
        board.swipeDown(velocity: .slow)
        shot("after-scroll-down")
        // Relaunch: same board, nothing lost, strip empty.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40))
        pause(3)
        shot("relaunch")
    }

    /// An imported multi-folder board: folders forward and back, Home, a word inside, and the
    /// open folder remembered across a relaunch.
    func testFolderNavigationScript() throws {
        let board = ProcessInfo.processInfo.environment["HV_GATE_BOARD"] ?? ""
        // A relative path is resolved by the app inside its own Documents folder (device runs push the board there).
        try XCTSkipUnless(board.hasPrefix("/") ? FileManager.default.fileExists(atPath: board) : !board.isEmpty, "set HV_GATE_BOARD to a bestwishes.json")
        resetBoard()
        let app = XCUIApplication()
        app.launchArguments = ["-KidMode", "-ImportBoard", board]
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 90))
        pause(Double(ProcessInfo.processInfo.environment["HV_GATE_IMPORT_WAIT"] ?? "") ?? 25) // the import finishes
        app.terminate()
        app.launchArguments = ["-KidMode"]
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40))
        pause(3)
        shot("imported-home")
        let folders = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'folder-'"))
        XCTAssertGreaterThan(folders.count, 1)
        tapElement(folders.element(boundBy: 1), "second folder")
        pause(1.5)
        shot("folder-open")
        let inner = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'card-'"))
        tapElement(inner.element(boundBy: 0), "first word in folder")
        pause(1.6)
        shot("word-in-folder")
        tapElement(inner.element(boundBy: 2), "third word in folder")
        pause(1.6)
        shot("second-word-in-folder")
        tapElement(app.buttons["folderBack"], "Back")
        pause(1.5)
        shot("back-to-home")
        tapElement(folders.element(boundBy: 0), "first folder")
        pause(1.5)
        shot("first-folder")
        // The open folder is remembered across a relaunch.
        pause(1)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40))
        pause(3)
        shot("relaunch-in-folder")
        tapElement(app.buttons["folderHome"], "Home")
        pause(1.5)
        shot("home-button")
        tapElement(app.descendants(matching: .any)["speakSentence"], "Speak")
        pause(5)
        shot("speak-from-imported")
        tapElement(app.descendants(matching: .any)["clearSentence"], "clear")
        pause(0.5)
        shot("cleared")
    }

    /// Hold to edit and back, with the board visible each way.
    func testEditModeBasics() {
        resetBoard()
        let app = XCUIApplication()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40))
        pause(3)
        shot("kid-mode")
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10), "no edit lock")
        lock.press(forDuration: 3.4)
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 3), "edit mode did not open")
        pause(1)
        shot("edit-mode")
        // A tile opens its editor in edit mode instead of speaking.
        let list = words(app)
        if list.count > 0, list.element(boundBy: 0).isHittable { list.element(boundBy: 0).tap() }
        pause(1.2)
        shot("edit-mode-tile-tapped")
        let cancel = app.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 2) { cancel.tap() }
        pause(0.8)
        app.buttons["doneEditing"].tap()
        pause(1)
        shot("back-to-kid-mode")
    }
}
