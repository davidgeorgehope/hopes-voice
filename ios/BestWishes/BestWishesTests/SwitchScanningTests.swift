import XCTest
import UIKit
@testable import BestWishes

@MainActor
final class SwitchScanningTests: XCTestCase {
    func testDefaultSettingsAreOff() {
        XCTAssertEqual(SwitchScanSettings.default.mode, .off)
        XCTAssertEqual(ProfileSettings.default.resolvedSwitchScan.mode, .off)
        XCTAssertEqual(SwitchScanSettings.default.speed, .medium)
        XCTAssertTrue(SwitchScanSettings.default.pauseOnFirst)
        XCTAssertFalse(SwitchScanSettings.default.speakName)
        XCTAssertEqual(SwitchScanSettings.default.selectKey, "space")
        XCTAssertEqual(SwitchScanSettings.default.nextKey, "return")
    }

    func testModeTitlesUsePlainWords() {
        XCTAssertEqual(SwitchScanMode.off.title, "Off")
        XCTAssertEqual(SwitchScanMode.auto.title, "Moves by itself")
        XCTAssertEqual(SwitchScanMode.step.title, "I press to move")
        XCTAssertEqual(SwitchScanSpeed.slow.title, "Slow")
        XCTAssertEqual(SwitchScanSpeed.medium.title, "Medium")
        XCTAssertEqual(SwitchScanSpeed.fast.title, "Fast")
        XCTAssertGreaterThan(SwitchScanSpeed.slow.seconds, SwitchScanSpeed.medium.seconds)
        XCTAssertGreaterThan(SwitchScanSpeed.medium.seconds, SwitchScanSpeed.fast.seconds)
        XCTAssertGreaterThan(SwitchScanSpeed.medium.firstPauseSeconds, SwitchScanSpeed.medium.seconds)
    }

    func testMoveNextWrapsAndSelectCallsActivate() {
        let scanner = SwitchScanner()
        var activated: [String] = []
        scanner.onActivate = { activated.append($0.id) }
        scanner.setTargets([
            SwitchScanTarget(id: "speakSentence", name: "Speak", group: .bar),
            SwitchScanTarget(id: "coreWord-want", name: "want", group: .core),
            SwitchScanTarget(id: "card-more", name: "more", group: .board),
        ])
        scanner.apply(SwitchScanSettings(mode: .step))
        XCTAssertEqual(scanner.currentID, "speakSentence")
        scanner.moveNext()
        XCTAssertEqual(scanner.currentID, "coreWord-want")
        scanner.moveNext()
        XCTAssertEqual(scanner.currentID, "card-more")
        scanner.moveNext()
        XCTAssertEqual(scanner.currentID, "speakSentence")
        scanner.select()
        XCTAssertEqual(activated, ["speakSentence"])
    }

    func testStepKeysSelectAndMove() {
        let scanner = SwitchScanner()
        var activated = 0
        scanner.onActivate = { _ in activated += 1 }
        scanner.setTargets([
            SwitchScanTarget(id: "a", name: "A", group: .bar),
            SwitchScanTarget(id: "b", name: "B", group: .core),
        ])
        scanner.apply(SwitchScanSettings(mode: .step, selectKey: "space", nextKey: "return"))
        XCTAssertTrue(scanner.handleKey(" "))
        XCTAssertEqual(activated, 1)
        XCTAssertTrue(scanner.handleKey("enter"))
        XCTAssertEqual(scanner.currentID, "b")
        XCTAssertFalse(scanner.handleKey("tab"))
    }

    func testOffIgnoresKeysAndClearsHighlight() {
        let scanner = SwitchScanner()
        scanner.setTargets([SwitchScanTarget(id: "a", name: "A", group: .bar)])
        scanner.apply(SwitchScanSettings(mode: .off))
        XCTAssertFalse(scanner.isOn)
        XCTAssertNil(scanner.currentID)
        XCTAssertFalse(scanner.handleKey("space"))
    }

    func testSetTargetsKeepsTheCurrentItemWhenItRemains() {
        let scanner = SwitchScanner()
        scanner.setTargets([
            SwitchScanTarget(id: "a", name: "A", group: .bar),
            SwitchScanTarget(id: "b", name: "B", group: .core),
        ])
        scanner.apply(SwitchScanSettings(mode: .step))
        scanner.moveNext()
        XCTAssertEqual(scanner.currentID, "b")
        scanner.setTargets([
            SwitchScanTarget(id: "b", name: "B", group: .core),
            SwitchScanTarget(id: "c", name: "C", group: .board),
        ])
        XCTAssertEqual(scanner.currentID, "b")
    }

    func testNormalizedKeys() {
        XCTAssertEqual(SwitchScanner.normalizedKey(" "), "space")
        XCTAssertEqual(SwitchScanner.normalizedKey("Spacebar"), "space")
        XCTAssertEqual(SwitchScanner.normalizedKey("Enter"), "return")
        XCTAssertEqual(SwitchScanner.normalizedKey("\t"), "tab")
        XCTAssertEqual(SwitchScanner.normalizedKey("A"), "a")
    }

    func testSpokenCueUsesTheTargetName() {
        let scanner = SwitchScanner()
        var cues: [String] = []
        scanner.onCue = { cues.append($0) }
        var settings = SwitchScanSettings(mode: .step)
        settings.speakName = true
        scanner.apply(settings)
        scanner.setTargets([
            SwitchScanTarget(id: "speakSentence", name: "Speak", group: .bar),
            SwitchScanTarget(id: "coreWord-want", name: "want", group: .core),
        ])
        XCTAssertEqual(cues.last, "Speak")
        scanner.moveNext()
        XCTAssertEqual(cues.last, "want")
    }
}

/// UIKit's rule for press handling: a view that keeps a press from `super` in `pressesBegan`
/// must also handle that press's change, end, and cancel. Overriding only `pressesBegan` (as the
/// switch key catcher once did) leaves UIKit with presses that began but never ended.
final class SwitchKeyPressContractTests: XCTestCase {
    func testKeyCatcherHandlesEveryPressPhase() {
        let selectors = [
            #selector(UIResponder.pressesBegan(_:with:)),
            #selector(UIResponder.pressesChanged(_:with:)),
            #selector(UIResponder.pressesEnded(_:with:)),
            #selector(UIResponder.pressesCancelled(_:with:)),
        ]
        for selector in selectors {
            XCTAssertNotEqual(
                SwitchKeyView.instanceMethod(for: selector),
                UIView.instanceMethod(for: selector),
                "SwitchKeyView must override \(selector)"
            )
        }
    }

    func testUnclaimedPressPhasesDoNotCrash() {
        let view = SwitchKeyView()
        view.onKey = { _ in true }
        view.pressesBegan([], with: nil)
        view.pressesChanged([], with: nil)
        view.pressesEnded([], with: nil)
        view.pressesCancelled([], with: nil)
    }
}
