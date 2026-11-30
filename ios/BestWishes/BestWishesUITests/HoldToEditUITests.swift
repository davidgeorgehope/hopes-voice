import XCTest

/// Regression tests for issue #28: holding the toolbar Edit lock must switch to Edit mode
/// as soon as the hold completes, with no navigation (such as tapping Home) in between.
/// Issue #122: the lock reads "Hold to edit", counts down 3-2-1, explains itself after a quick
/// tap, and an optional PIN can be set from Edit mode.
final class HoldToEditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchKidMode(live: Bool = false) -> XCUIApplication {
        let app = XCUIApplication.hopesVoice()
        // Offline, empty board, kid mode: nothing else on screen can change state.
        app.launchArguments = live ? ["-KidMode"] : ["-KidMode", "-UIEmptyBoard", "-APIBaseURL", "http://127.0.0.1:9"]
        app.launch()
        return app
    }

    func testOneFingerHoldEntersEditWithoutNavigation() {
        let app = launchKidMode()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10), "kid-mode Edit lock should be visible")
        XCTAssertFalse(app.buttons["doneEditing"].exists)

        lock.press(forDuration: 3.4)

        XCTAssertTrue(
            app.buttons["doneEditing"].waitForExistence(timeout: 2),
            "Edit chrome (Done) must appear right after the hold, without tapping Home"
        )
        XCTAssertFalse(app.descendants(matching: .any)["editLock"].exists)
    }

    /// Accessibility queries can force a SwiftUI refresh, so also check what is actually on screen.
    func testScreenPixelsChangeAfterHoldWithoutAnyQuery() throws {
        try screenChangesAfterHold(live: false)
    }

    func testScreenPixelsChangeAfterHoldOnLiveBoard() throws {
        try screenChangesAfterHold(live: true)
    }

    private func screenChangesAfterHold(live: Bool) throws {
        let app = launchKidMode(live: live)
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        let before = app.screenshot().image
        lock.press(forDuration: 3.4)
        Thread.sleep(forTimeInterval: 1)
        let after = app.screenshot().image
        for (name, image) in [("before", before), ("after", after)] {
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let change = Self.changedFraction(before, after)
        XCTAssertGreaterThan(change, 0.01, "screen did not visibly change after the hold (changed \(change))")
    }

    private static func changedFraction(_ a: UIImage, _ b: UIImage) -> Double {
        func pixels(_ image: UIImage) -> [UInt8]? {
            guard let cg = image.cgImage else { return nil }
            let w = 64, h = 128
            var data = [UInt8](repeating: 0, count: w * h * 4)
            let ok = data.withUnsafeMutableBytes { buffer -> Bool in
                guard let ctx = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            return ok ? data : nil
        }
        guard let pa = pixels(a), let pb = pixels(b), pa.count == pb.count else { return 1 }
        var differing = 0
        for i in stride(from: 0, to: pa.count, by: 4) {
            let d = abs(Int(pa[i]) - Int(pb[i])) + abs(Int(pa[i + 1]) - Int(pb[i + 1])) + abs(Int(pa[i + 2]) - Int(pb[i + 2]))
            if d > 40 { differing += 1 }
        }
        return Double(differing) / Double(pa.count / 4)
    }

    func testShortTapDoesNotEnterEdit() {
        let app = launchKidMode()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        lock.tap()
        XCTAssertFalse(app.buttons["doneEditing"].waitForExistence(timeout: 1))
        XCTAssertTrue(lock.exists)
    }

    func testDoneReturnsToKidMode() {
        let app = launchKidMode()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        lock.press(forDuration: 3.4)
        let done = app.buttons["doneEditing"]
        XCTAssertTrue(done.waitForExistence(timeout: 2))
        done.tap()
        XCTAssertTrue(app.descendants(matching: .any)["editLock"].waitForExistence(timeout: 2))
    }

    func testSecondHoldAfterDoneEntersEditAgain() {
        let app = launchKidMode(live: true)
        for round in 1...2 {
            let lock = app.descendants(matching: .any)["editLock"]
            XCTAssertTrue(lock.waitForExistence(timeout: 10), "round \(round): lock visible")
            lock.press(forDuration: 3.4)
            let done = app.buttons["doneEditing"]
            XCTAssertTrue(done.waitForExistence(timeout: 2), "round \(round): Done visible after hold")
            done.tap()
        }
    }

    func testHoldOnEditButtonWhenCaregiverAlreadyUnlocked() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-CaregiverMode"]
        app.launch()
        let edit = app.buttons["editBoard"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.press(forDuration: 2.0)
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 2))
    }

    func testHoldJustPastThresholdThenQuickLift() {
        let app = launchKidMode(live: true)
        for (round, duration) in [3.1, 3.25].enumerated() {
            let lock = app.descendants(matching: .any)["editLock"]
            XCTAssertTrue(lock.waitForExistence(timeout: 10), "round \(round)")
            lock.press(forDuration: duration)
            Thread.sleep(forTimeInterval: 0.6)
            let after = app.screenshot().image
            XCTAssertNotNil(after)
            XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 2), "round \(round) at \(duration)s")
            app.buttons["doneEditing"].tap()
        }
    }

    /// The title stays holdable on every screen size, including a narrow phone where the
    /// toolbar is full: holding it unlocks caregiver tools.
    func testHoldingTheTitleUnlocksCaregiverTools() {
        let app = launchKidMode(live: true)
        let title = app.descendants(matching: .any)["boardTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "title visible in kid mode")
        XCTAssertGreaterThan(title.frame.width, 30, "title is wide enough to hold, not squeezed")
        XCTAssertTrue(title.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["profileSwitcher"].exists)
        title.press(forDuration: 2.0)
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 3), "hold on the title unlocks caregiver tools")
        XCTAssertTrue(app.descendants(matching: .any)["profileSwitcher"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "after-title-hold"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["doneEditing"].tap()
    }

    // MARK: Issue #122

    func testKidModeLockReadsHoldToEdit() {
        let app = launchKidMode()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        XCTAssertEqual(lock.label, "Hold to edit", "the lock tells a grown-up what to do")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "hold-to-edit-label"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testShortTapShowsHoldForThreeSecondsHint() {
        let app = launchKidMode(live: true)
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        lock.tap()
        let hint = app.descendants(matching: .any)["holdToEditHint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 2), "a quick tap explains how to unlock")
        XCTAssertTrue(hint.label.contains("Hold for 3 seconds to edit"), "hint was \(hint.label)")
        XCTAssertFalse(app.buttons["doneEditing"].exists, "a tap never enters Edit")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "hold-to-edit-tap-hint"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(
            waitForDisappearance(hint, timeout: 6),
            "the hint goes away on its own"
        )
    }

    func testLettingGoBeforeTheCountdownEndsDoesNotUnlock() {
        let app = launchKidMode()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 10))
        lock.press(forDuration: 1.6)
        XCTAssertFalse(app.buttons["doneEditing"].waitForExistence(timeout: 1), "1.6s is not long enough any more")
        XCTAssertTrue(app.descendants(matching: .any)["holdToEditHint"].waitForExistence(timeout: 2))
        XCTAssertTrue(lock.exists)
    }

    func testPINSetInEditModeIsAskedAfterTheNextHold() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-EditMode", "-APIBaseURL", "http://127.0.0.1:9"]
        app.launch()

        let pinButton = app.buttons["editPINButton"]
        XCTAssertTrue(pinButton.waitForExistence(timeout: 20), "Edit mode offers a PIN option")
        XCTAssertEqual(pinButton.label, "Caregiver PIN is off")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "edit-mode-pin-option"
        shot.lifetime = .keepAlways
        add(shot)

        pinButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pinPad"].waitForExistence(timeout: 5))
        enterPIN(app, "2468")
        enterPIN(app, "2468")
        XCTAssertTrue(waitForDisappearance(app.descendants(matching: .any)["pinPad"], timeout: 5))
        XCTAssertTrue(
            app.buttons["Caregiver PIN is on"].waitForExistence(timeout: 5),
            "the PIN button shows the PIN is on"
        )

        app.buttons["lockCaregiver"].tap()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        lock.press(forDuration: 3.4)
        XCTAssertTrue(app.descendants(matching: .any)["pinPad"].waitForExistence(timeout: 5), "the hold asks for the PIN")
        XCTAssertFalse(app.buttons["doneEditing"].exists)
        enterPIN(app, "2468")
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 5), "the right PIN opens Edit")
    }

    func testPINCanBeTurnedOffFromEditMode() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard", "-SetCaregiverPIN", "1234", "-EditMode", "-APIBaseURL", "http://127.0.0.1:9"]
        app.launch()

        let pinButton = app.buttons["editPINButton"]
        XCTAssertTrue(pinButton.waitForExistence(timeout: 20))
        XCTAssertEqual(pinButton.label, "Caregiver PIN is on")
        pinButton.tap()
        let turnOff = app.buttons["Turn off PIN"].firstMatch
        XCTAssertTrue(turnOff.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Change PIN"].firstMatch.exists)
        turnOff.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pinPad"].waitForExistence(timeout: 5))
        enterPIN(app, "1234")
        XCTAssertTrue(app.buttons["Caregiver PIN is off"].waitForExistence(timeout: 5))

        app.buttons["lockCaregiver"].tap()
        let lock = app.descendants(matching: .any)["editLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        lock.press(forDuration: 3.4)
        XCTAssertTrue(app.buttons["doneEditing"].waitForExistence(timeout: 3), "no PIN means the hold goes straight to Edit")
    }

    private func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    private func enterPIN(_ app: XCUIApplication, _ pin: String) {
        for digit in pin {
            let key = app.descendants(matching: .any)["pinDigit-\(digit)"].firstMatch
            XCTAssertTrue(key.waitForExistence(timeout: 3), "PIN key \(digit) should be on the pad")
            key.tap()
        }
    }
}
