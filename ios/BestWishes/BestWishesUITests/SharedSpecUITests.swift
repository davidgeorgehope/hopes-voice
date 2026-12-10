import XCTest

/// Runs one scenario of tests/shared/behavior-spec.json, the platform-neutral behavior spec the Android
/// SharedSpecTest runs too, and writes what it saw to HV_SHARED_OUT. tests/shared/check.py judges that file and the
/// app's speak.log against the spec; this test only fails when it cannot run. tests/shared/run.sh ios drives it.
/// Separate from the locked BehaviorGateUITests, which it does not change. Skipped unless HV_SHARED_SPEC is set.
final class SharedSpecUITests: XCTestCase {
    private let app = XCUIApplication()

    func testSharedSpecScenario() throws {
        let env = ProcessInfo.processInfo.environment
        let specPath = env["HV_SHARED_SPEC"] ?? ""
        try XCTSkipIf(specPath.isEmpty, "set HV_SHARED_SPEC to tests/shared/behavior-spec.json")
        let wanted = env["HV_SHARED_SCENARIO"] ?? ""
        let spec = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: specPath))) as? [String: Any] ?? [:]
        let base = URL(fileURLWithPath: specPath).deletingLastPathComponent()
        let scenarios = spec["scenarios"] as? [[String: Any]] ?? []
        let scenario = try XCTUnwrap(scenarios.first { $0["id"] as? String == wanted }, "no scenario \(wanted)")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait

        // Every scenario starts from the default board, as the behavior gate does.
        app.launchArguments = ["-ClearImportedBoard"]
        app.launch()
        pause(2)
        app.terminate()

        var observed: [[String: Any]] = []
        for step in scenario["steps"] as? [[String: Any]] ?? [] {
            var record: [String: Any] = ["id": step["id"] as? String ?? ""]
            if let error = act(step, base: base) { record["error"] = error }
            pause(step["wait"] as? Double ?? 1.6)
            observe(step["expect"] as? [String: Any] ?? [:], into: &record)
            observed.append(record)
        }
        let result: [String: Any] = ["platform": "ios", "scenario": wanted, "steps": observed]
        if let out = env["HV_SHARED_OUT"], !out.isEmpty {
            let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: out))
        }
    }

    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    private var any: XCUIElementQuery { app.descendants(matching: .any) }

    /// Board buttons by what they show: words are card-/coreWord- with the word as label, folders are folder- with "<name> folder".
    private func tile(_ label: String, folder: Bool?) -> XCUIElement {
        let word = NSPredicate(format: "(identifier BEGINSWITH 'card-' OR identifier BEGINSWITH 'coreWord-') AND label ==[c] %@", label)
        let box = NSPredicate(format: "identifier BEGINSWITH 'folder-' AND label ==[c] %@", "\(label) folder")
        switch folder {
        case .some(true): return any.matching(box).firstMatch
        case .some(false): return any.matching(word).firstMatch
        case .none: return any.matching(NSCompoundPredicate(orPredicateWithSubpredicates: [word, box])).firstMatch
        }
    }

    private func launch(_ arguments: [String], wait: TimeInterval) -> String? {
        app.terminate()
        app.launchArguments = ["-KidMode"] + arguments
        app.launch()
        return app.scrollViews["boardScroll"].waitForExistence(timeout: wait) ? nil : "board did not appear"
    }

    private func tap(_ element: XCUIElement, _ what: String) -> String? {
        guard element.waitForExistence(timeout: 10) else { return "missing \(what)" }
        element.tap()
        return nil
    }

    /// Returns an error message when the step could not be done.
    private func act(_ step: [String: Any], base: URL) -> String? {
        let label = step["label"] as? String ?? ""
        switch step["action"] as? String ?? "" {
        case "launch":
            if let path = step["import"] as? String {
                let board = base.appendingPathComponent(path).path
                if let error = launch(["-ImportBoard", board], wait: 90) { return error }
                pause(step["settle"] as? Double ?? 25)
            } else {
                // A starter preset (#172) rides on the launch arguments the app already honors.
                var arguments: [String] = []
                if let starter = step["starter"] as? String { arguments += ["-StarterBoard", starter] }
                if let notReady = step["not_ready"] as? String { arguments += ["-NotReady", notReady] }
                if let error = launch(arguments, wait: 40) { return error }
                pause(step["settle"] as? Double ?? 3)
            }
            return nil
        case "relaunch":
            let error = launch([], wait: 40)
            pause(3)
            return error
        case "tap_word": return tap(tile(label, folder: false), "word \(label)")
        case "tap_folder": return tap(tile(label, folder: true), "folder \(label)")
        case "back": return tap(app.buttons["folderBack"], "Back")
        case "home": return tap(app.buttons["folderHome"], "Home")
        case "speak": return tap(any["speakSentence"], "Speak")
        // The message bar itself: on the default compact bar a tap speaks the sentence.
        case "tap_bar": return tap(any["sentenceStrip"].firstMatch, "message bar")
        case "backspace": return tap(any["backspaceSentence"], "Backspace")
        case "clear": return tap(any["clearSentence"], "Clear")
        default: return "unknown action"
        }
    }

    private func observe(_ expect: [String: Any], into record: inout [String: Any]) {
        // A chip can show up as more than one element with its identifier; keep one labelled element per chip.
        var byIndex: [Int: String] = [:]
        for element in any.matching(NSPredicate(format: "identifier BEGINSWITH 'stripChip-'")).allElementsBoundByIndex {
            let index = Int(element.identifier.dropFirst("stripChip-".count)) ?? 0
            if byIndex[index, default: ""].isEmpty { byIndex[index] = element.label }
        }
        let chips = byIndex.keys.sorted().map { byIndex[$0] ?? "" }
        record["strip"] = chips
        var tiles: [String: Bool] = [:]
        for label in (expect["visible"] as? [String] ?? []) + (expect["absent"] as? [String] ?? []) {
            tiles[label] = tile(label, folder: nil).exists
        }
        record["tiles"] = tiles
    }
}
