import XCTest
@testable import BestWishes

@MainActor
final class ButtonDisplayTests: XCTestCase {
    func testDefaultsArePictureAndWordBelowInRoundedMedium() {
        let settings = ProfileSettings.default
        XCTAssertEqual(settings.resolvedButtonContent, .pictureAndWord)
        XCTAssertFalse(settings.resolvedButtonWordAbove)
        XCTAssertEqual(settings.resolvedButtonTextSize, .medium)
        XCTAssertEqual(settings.resolvedButtonFont, .rounded)
        XCTAssertTrue(settings.resolvedButtonDisplay.showsPicture())
        XCTAssertTrue(settings.resolvedButtonDisplay.showsWord())
    }

    func testWordPositionFollowsMessageBarUntilSet() {
        var settings = ProfileSettings.default
        settings.messageBar.textAboveImage = true
        XCTAssertTrue(settings.resolvedButtonWordAbove)
        settings.buttonWordAbove = false
        XCTAssertFalse(settings.resolvedButtonWordAbove)
        settings.buttonWordAbove = true
        XCTAssertTrue(settings.resolvedButtonWordAbove)
    }

    func testPerButtonOverrideHidesTheWord() {
        let display = ButtonDisplay.default
        XCTAssertFalse(display.showsWord(.pictureOnly))
        XCTAssertTrue(display.showsPicture(.pictureOnly))
        XCTAssertTrue(display.showsWord(.wordOnly))
        XCTAssertFalse(display.showsPicture(.wordOnly))
        XCTAssertEqual(display.resolved(.pictureOnly), .pictureOnly)
        XCTAssertEqual(display.resolved(nil), .pictureAndWord)
    }

    func testCellStyleKeepsAContentOverrideAndLeavesOldFilesReadable() throws {
        let encoded = try JSONEncoder().encode(CellStyle(backgroundHex: "ABCDEF", borderHex: "123456", contentMode: .pictureOnly))
        let decoded = try JSONDecoder().decode(CellStyle.self, from: encoded)
        XCTAssertEqual(decoded.backgroundHex, "ABCDEF")
        XCTAssertEqual(decoded.contentMode, .pictureOnly)

        let old = Data(#"{"backgroundHex":"FCFCF7","borderHex":"1C1A17"}"#.utf8)
        let legacy = try JSONDecoder().decode(CellStyle.self, from: old)
        XCTAssertNil(legacy.contentMode)
        XCTAssertEqual(legacy, .default)
    }

    func testSettingsRoundTripThroughARelaunch() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("button-display-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AssetCache(root: root)
        let store = CardStore(cache: cache, player: SpeechPlayer(), profile: .child1)
        var draft = store.settings
        draft.buttonContent = .wordOnly
        draft.buttonWordAbove = true
        draft.buttonTextSize = .large
        draft.buttonFont = .plain
        store.updateSettings(draft)

        let revived = CardStore(cache: cache, player: SpeechPlayer(), profile: .child1)
        XCTAssertEqual(revived.settings.resolvedButtonContent, .wordOnly)
        XCTAssertTrue(revived.settings.resolvedButtonWordAbove)
        XCTAssertEqual(revived.settings.resolvedButtonTextSize, .large)
        XCTAssertEqual(revived.settings.resolvedButtonFont, .plain)
    }
}
