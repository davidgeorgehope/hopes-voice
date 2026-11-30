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
