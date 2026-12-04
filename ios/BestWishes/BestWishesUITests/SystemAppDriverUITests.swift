import XCTest

/// Steps another app on a device (for example TestFlight, to redeem an invite) from a short
/// script, keeping a screenshot and the element tree after every step. Skipped unless
/// HV_DRIVE_BUNDLE is set. HV_DRIVE_STEPS is "|"-separated: tap:<label>, type:<text>, wait:<s>.
/// A tap looks for a hittable button, cell, or other element whose label contains <label>.
final class SystemAppDriverUITests: XCTestCase {
    func testDriveSystemApp() throws {
        let env = ProcessInfo.processInfo.environment
        guard let bundle = env["HV_DRIVE_BUNDLE"], !bundle.isEmpty else {
            throw XCTSkip("Only runs when HV_DRIVE_BUNDLE is set")
        }
        let steps = (env["HV_DRIVE_STEPS"] ?? "").split(separator: "|").map(String.init)
        let app = XCUIApplication(bundleIdentifier: bundle)
        if env["HV_DRIVE_RELAUNCH"] == "1" { app.terminate(); app.launch() } else { app.activate() }
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        record(app, "00-start")
        for (index, step) in steps.enumerated() {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            let action = parts[0], argument = parts.count > 1 ? parts[1] : ""
            switch action {
            case "tap":
                let match = NSPredicate(format: "label CONTAINS[c] %@", argument)
                let candidates = [app.buttons, app.cells, app.staticTexts, app.links,
                                  app.descendants(matching: .any)].map { $0.matching(match) }
                var tapped = false
                for query in candidates where !tapped {
                    if query.firstMatch.waitForExistence(timeout: tapped ? 0 : 3) {
                        for i in 0..<min(query.count, 10) where !tapped {
                            let element = query.element(boundBy: i)
                            if element.isHittable { element.tap(); tapped = true }
                        }
                    }
                }
                XCTAssertTrue(tapped, "nothing hittable labelled \(argument)")
            case "type":
                let field = app.textFields.firstMatch
                if field.waitForExistence(timeout: 5) { field.tap(); field.typeText(argument) }
                else { XCTFail("no text field to type into") }
            case "wait":
                RunLoop.current.run(until: Date().addingTimeInterval(Double(argument) ?? 3))
            default:
                XCTFail("unknown step \(step)")
            }
            RunLoop.current.run(until: Date().addingTimeInterval(3))
            record(app, String(format: "%02d-%@", index + 1, action))
            if testRun?.failureCount ?? 0 > 0 { break }
        }
    }

    private func record(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"; tree.lifetime = .keepAlways; add(tree)
    }
}
