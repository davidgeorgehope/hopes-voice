import XCTest
import ObjectiveC

/// Hammering a fresh install the way a busy kid or a curious reviewer might: fast taps, long
/// messages, Speak spam, hardware-keyboard focus moves, rotation, backgrounding, other apps
/// taking memory, and launches with the server unreachable or hanging. Every step checks the
/// app is still in the foreground, so a crash or watchdog kill fails the test.
final class StressUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func stayAlive(_ app: XCUIApplication, seconds: Int, _ step: String) {
        for second in 0..<seconds {
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            XCTAssertEqual(app.state, .runningForeground, "app died \(second + 1)s into: \(step)")
        }
    }

    private func assertAlive(_ app: XCUIApplication, _ step: String) {
        XCTAssertEqual(app.state, .runningForeground, "app is not running after: \(step)")
    }

    private func skipGettingStarted(_ app: XCUIApplication) {
        let skip = app.buttons["Skip for now"]
        if skip.waitForExistence(timeout: 2) { skip.tap() }
    }

    private func cards(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'card-' OR identifier BEGINSWITH 'coreWord-'"
        ))
    }

    private func launch(_ app: XCUIApplication, _ step: String) {
        app.launch()
        XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 40), "no board: \(step)")
        skipGettingStarted(app)
    }

    /// Fast taps, a long message, and Speak pressed over and over while speech is still going.
    func testRapidTapsLongSentenceAndSpeakSpam() {
        let app = XCUIApplication()
        launch(app, "rapid taps")
        let buttons = cards(app)
        XCTAssertGreaterThan(buttons.count, 0)
        let count = min(buttons.count, 12)
        // 60 quick taps with no settle time: speech, strip, and predictions all churn.
        for index in 0..<60 {
            let card = buttons.element(boundBy: index % count)
            if card.exists && card.isHittable { card.tap() }
        }
        assertAlive(app, "60 rapid taps")
        keep(app, "long-sentence")
        let speak = app.buttons["speakSentence"]
        for _ in 0..<15 where speak.exists && speak.isHittable {
            speak.tap()
        }
        stayAlive(app, seconds: 8, "speak spam")
        // Tap words while the long message is still being spoken.
        speak.tapIfHittable()
        for index in 0..<10 {
            let card = buttons.element(boundBy: index % count)
            if card.exists && card.isHittable { card.tap() }
        }
        stayAlive(app, seconds: 5, "taps during speech")
        keep(app, "after-speak-spam")
    }

    /// Hardware keyboard: Tab, arrows, Return, and Space drive the focus engine, which has
    /// thrown UIKit assertions in past runs. Then the on-screen keyboard page with a long word.
    func testHardwareKeyboardFocusAndTypingPage() {
        let app = XCUIApplication()
        launch(app, "keyboard")
        // Once a hardware key moves focus, the app stops reporting "animations complete", and
        // XCUITest then waits 60 s before and after every later keystroke or tap (about 90 min
        // for this test). Skip those idle waits here; every key is still sent and every
        // stay-alive check still runs.
        let restoreIdleWaits = Self.skipIdleWaits()
        defer { restoreIdleWaits() }
        for _ in 0..<3 {
            for key in [XCUIKeyboardKey.tab, .downArrow, .rightArrow, .upArrow, .leftArrow, .tab] {
                app.typeKey(key, modifierFlags: [])
            }
            app.typeKey(.space, modifierFlags: [])
            app.typeKey(.return, modifierFlags: [])
            app.typeKey(.tab, modifierFlags: .shift)
            app.typeKey(.escape, modifierFlags: [])
        }
        for letter in "hello" { app.typeKey(String(letter), modifierFlags: []) }
        stayAlive(app, seconds: 3, "hardware keys on the board")

        let keyboard = app.buttons["openKeyboard"]
        if keyboard.exists && keyboard.isHittable {
            keyboard.tap()
            if app.buttons["key-h"].waitForExistence(timeout: 5) {
                for letter in "helloiwanttogooutsideplease" {
                    let key = app.buttons["key-\(letter)"]
                    if key.exists && key.isHittable { key.tap() }
                }
                app.typeKey(.tab, modifierFlags: [])
                app.typeKey(.return, modifierFlags: [])
                for letter in "more" { app.typeKey(String(letter), modifierFlags: []) }
            }
            stayAlive(app, seconds: 4, "typing page")
            keep(app, "keyboard-page")
            app.buttons["keyboardClose"].firstMatch.tapIfHittable()
        }
        stayAlive(app, seconds: 2, "keyboard closed")
    }

    /// Makes XCUITest skip its pre- and post-event waits for the app to become idle.
    private static func skipIdleWaits() -> () -> Void {
        guard let cls: AnyClass = NSClassFromString("XCUIApplicationProcess") else {
            XCTFail("XCUIApplicationProcess not found")
            return {}
        }
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        var saved: [(Method, IMP)] = []
        for name in ["shouldSkipPreEventQuiescence", "shouldSkipPostEventQuiescence"] {
            guard let method = class_getInstanceMethod(cls, NSSelectorFromString(name)) else {
                XCTFail("\(name) not found")
                continue
            }
            saved.append((method, method_getImplementation(method)))
            method_setImplementation(method, imp_implementationWithBlock(yes))
        }
        return { for (method, imp) in saved { method_setImplementation(method, imp) } }
    }

    /// Hold to edit, then rotate and background in edit mode and in kid mode.
    func testRotateBackgroundAndEditMode() {
        let app = XCUIApplication()
        launch(app, "rotate")
        let orientations: [UIDeviceOrientation] = [.landscapeLeft, .portrait, .landscapeRight, .portraitUpsideDown, .landscapeLeft, .portrait]
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            stayAlive(app, seconds: 2, "rotate \(orientation.rawValue)")
        }
        let lock = app.descendants(matching: .any)["editLock"]
        if lock.exists && lock.isHittable {
            lock.press(forDuration: 3.4)
            stayAlive(app, seconds: 3, "hold to edit")
            skipGettingStarted(app)
            keep(app, "edit-mode")
            for orientation in orientations {
                XCUIDevice.shared.orientation = orientation
                stayAlive(app, seconds: 2, "edit rotate \(orientation.rawValue)")
            }
            keep(app, "edit-mode-rotated")
        }
        for cycle in 0..<5 {
            XCUIDevice.shared.press(.home)
            RunLoop.current.run(until: Date().addingTimeInterval(cycle.isMultiple(of: 2) ? 1 : 6))
            app.activate()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "did not come back, cycle \(cycle)")
            stayAlive(app, seconds: 2, "foreground \(cycle)")
        }
        keep(app, "after-background-cycles")
    }

    /// Other apps take the foreground and memory; coming back must restore or relaunch cleanly.
    func testOtherAppsThenReturn() {
        let app = XCUIApplication()
        launch(app, "other apps")
        #if targetEnvironment(simulator)
        // Recent simulator runtimes ship only Settings and Safari of these.
        let others = ["com.apple.Preferences", "com.apple.mobilesafari"]
        #else
        let others = ["com.apple.Preferences", "com.apple.calculator", "com.apple.mobilesafari", "com.apple.camera"]
        #endif
        for (round, bundle) in (others + others).enumerated() {
            let other = XCUIApplication(bundleIdentifier: bundle)
            other.activate()
            RunLoop.current.run(until: Date().addingTimeInterval(3))
            app.activate()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "did not return after \(bundle)")
            XCTAssertTrue(app.scrollViews["boardScroll"].waitForExistence(timeout: 20), "no board after \(bundle) round \(round)")
            stayAlive(app, seconds: 2, "back from \(bundle)")
        }
        for bundle in others { XCUIApplication(bundleIdentifier: bundle).terminate() }
        keep(app, "after-other-apps")
    }

    /// Server unreachable (connection refused) and server hanging (no reply): the board must
    /// still come up from what's on the device, and taps and Speak must still work.
    func testOfflineAndHangingServerLaunches() {
        for (name, url) in [("refused", "http://127.0.0.1:9"), ("hanging", "http://10.255.255.1")] {
            let app = XCUIApplication()
            app.launchArguments += ["-APIBaseURL", url]
            launch(app, "server \(name)")
            stayAlive(app, seconds: 15, "server \(name) idle")
            let buttons = cards(app)
            XCTAssertGreaterThan(buttons.count, 0, "no words with server \(name)")
            for index in 0..<min(6, buttons.count) {
                buttons.element(boundBy: index).tapIfHittable()
                RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            }
            app.buttons["speakSentence"].tapIfHittable()
            app.scrollViews["boardScroll"].swipeDown()
            stayAlive(app, seconds: 6, "server \(name) taps and refresh")
            keep(app, "server-\(name)")
            app.terminate()
        }
    }
}

private extension XCUIElement {
    func tapIfHittable() {
        if exists && isHittable { tap() }
    }
}
