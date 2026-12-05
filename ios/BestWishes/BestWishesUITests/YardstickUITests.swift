import XCTest

/// Same-harness yardstick against another AAC app installed on the same iPad. It launches the app and taps one
/// word, then clears its message window; it never opens a settings screen or changes a setting. XCUITest's `tap()`
/// returns once the app is idle again, so the duration of the call is delivery plus every bit of work the app
/// did for that tap, measured the same way in both apps. Results are reported through a failing assertion so they
/// land in the test log. Skipped unless HV_YARDSTICK=1.
final class YardstickUITests: XCTestCase {
    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    private func summary(_ name: String, _ samples: [Double]) -> String {
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        return "YARD \(name) n=\(samples.count) median=\(Int(median)) min=\(Int(sorted.first!)) max=\(Int(sorted.last!)) ms all=\(samples.map { Int($0) })"
    }

    private func timedTaps(_ app: XCUIApplication, _ target: XCUIElement, rounds: Int, reset: () -> Void) -> [Double] {
        // Resolve the element once, then tap its centre by coordinate so each sample excludes element lookup and
        // survives the app relabelling the cell afterwards.
        let frame = target.frame
        let window = app.windows.firstMatch.frame
        let point = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - window.minX, dy: frame.midY - window.minY))
        var out: [Double] = []
        for _ in 0..<rounds {
            let began = CFAbsoluteTimeGetCurrent()
            point.tap()
            out.append((CFAbsoluteTimeGetCurrent() - began) * 1000)
            pause(1.0)
            reset()
            pause(0.8)
        }
        return out
    }

    func testTapDurationBothApps() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_YARDSTICK"] == "1" && ProcessInfo.processInfo.environment["HV_YARDSTICK_BUNDLE"] != nil, "yardstick only")
        let rounds = Int(ProcessInfo.processInfo.environment["HV_PERF_ROUNDS"] ?? "") ?? 10
        var lines: [String] = []

        let other = XCUIApplication(bundleIdentifier: ProcessInfo.processInfo.environment["HV_YARDSTICK_BUNDLE"] ?? "")
        other.launch(); pause(5)
        let word = other.cells["I"]
        if word.waitForExistence(timeout: 20) {
            let clear = other.buttons["Clear Message"]
            lines.append(summary("other-app word tap", timedTaps(other, word, rounds: rounds) { if clear.exists { clear.tap() } }))
        } else { lines.append("YARD other-app: word 'I' not found") }
        other.terminate()

        let ours = XCUIApplication()
        ours.launchArguments = ["-KidMode"]
        ours.launch(); pause(5)
        let card = ours.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'coreWord-' OR identifier BEGINSWITH 'card-'")).firstMatch
        if card.waitForExistence(timeout: 20) {
            let clear = ours.buttons["clearSentence"]
            lines.append(summary("hopes-voice word tap", timedTaps(ours, card, rounds: rounds) { if clear.exists { clear.tap() } }))
        } else { lines.append("YARD hopes-voice: card-all not found") }
        XCTFail(lines.joined(separator: "\n"))
    }
}
