import XCTest

extension XCUIApplication {
    /// The app as UI tests launch it: on the shared demo board (food folder, car, ...)
    /// rather than the starter words a brand-new install gets.
    static func hopesVoice() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HV_TEST_BOARD_SEED"] = "legacy"
        return app
    }
}

extension XCUIApplication {
    /// Scrolls the Settings form until `element` is hittable and sits fully inside the visible part of the form,
    /// below the title bar. It drags slowly and holds before lifting, so the list does not fling past the row,
    /// and it drags back down when a row has gone above the title bar. Returns whether the element got there.
    @discardableResult
    func scrollSettings(to element: XCUIElement, maxDrags: Int = 40) -> Bool {
        let form = collectionViews.firstMatch.exists ? collectionViews.firstMatch : scrollViews.firstMatch
        guard form.waitForExistence(timeout: 10) else { return false }
        for _ in 0..<maxDrags {
            let area = form.frame
            let bar = navigationBars.firstMatch
            let top = max(area.minY, bar.exists ? bar.frame.maxY : area.minY)
            let bottom = area.maxY
            let step = (bottom - top) * 0.4
            var move = -step
            if element.waitForExistence(timeout: 0.5) {
                let frame = element.frame
                if frame.minY >= top, frame.maxY <= bottom {
                    if element.isHittable { return true }
                    move = -40
                } else if frame.minY < top {
                    move = min(step, top - frame.minY + 40)
                } else {
                    move = -min(step, frame.maxY - bottom + 40)
                }
            }
            // Start the drag near the leading edge, on row labels rather than on controls.
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: move < 0 ? 0.8 : 0.2))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: move)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        return element.exists && element.isHittable
    }
}

extension XCUIApplication {
    /// Waits for a board button such as card-car after launch. On a fresh install the demo board comes
    /// from the server, and on a slow hosted runner that download can still be running when the usual
    /// 20 s wait ends, so this waits longer. If the button is still missing, it relaunches once with the
    /// same arguments (a download that finished after the wait is then on disk) and waits again.
    /// Returns whether the button showed up; the caller keeps its own assertion.
    @discardableResult
    func waitForBoardButton(_ element: XCUIElement, timeout: TimeInterval = 45) -> Bool {
        if element.waitForExistence(timeout: timeout) { return true }
        terminate()
        launch()
        return element.waitForExistence(timeout: timeout)
    }
}
