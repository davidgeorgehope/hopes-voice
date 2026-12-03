import XCTest
@testable import BestWishes

@MainActor
final class ButtonDisplayTests: XCTestCase {
    func testDefaultsArePictureAndWordAboveInRoundedMedium() {
        let settings = ProfileSettings.default
        XCTAssertEqual(settings.resolvedButtonContent, .pictureAndWord)
        XCTAssertTrue(settings.resolvedButtonWordAbove)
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

    func testHyphenatedAndTwoWordLabelsWrapInsteadOfEllipsizing() {
        XCTAssertEqual(PecsCardLabelLayout.lineLimit, 2)
        XCTAssertLessThan(PecsCardLabelLayout.minimumScale, 1)
        XCTAssertGreaterThan(PecsCardLabelLayout.minimumScale, 0)

        let hyphenated = PecsCardLabelLayout.wrappableText("trick-or-treat")
        XCTAssertTrue(hyphenated.contains("\u{200B}"))
        XCTAssertEqual(hyphenated.replacingOccurrences(of: "\u{200B}", with: ""), "trick-or-treat")
        XCTAssertFalse(hyphenated.contains("…"))
        XCTAssertFalse(hyphenated.contains("trick-or-t..."))

        let social = PecsCardLabelLayout.wrappableText("Social Skills")
        XCTAssertEqual(social, "Social Skills")
        for title in ["Social Skills", "School Toys", "Home Toys"] {
            XCTAssertFalse(title.contains("..."))
            XCTAssertGreaterThanOrEqual(PecsCardLabelLayout.lineLimit, title.split(separator: " ").count)
        }
    }

    func testFolderTitlesSitBelowTheTabNotch() {
        let inset = FolderTabShape.contentTopInset(lineWidth: 5)
        let tab = FolderTabShape.tabHeight(in: CGSize(width: 80, height: 120))
        XCTAssertLessThanOrEqual(tab, 20)
        XCTAssertGreaterThan(inset, tab)
        XCTAssertGreaterThanOrEqual(inset, 20 + 4)
        // A two-line title starting at `inset` cannot overlap the tab itself.
        XCTAssertGreaterThanOrEqual(inset, FolderTabShape.tabHeight(in: CGSize(width: 200, height: 200)) + 4)
    }

    func testGlyphFontSizeFillsMostOfABoardTile() {
        // A typical compact board cell is much larger than the 15 pt caption
        // currently used on word tiles. A numeral or letter should fill the panel.
        let tile = CGSize(width: 80, height: 120)
        let eight = GlyphTile.fontSize(fitting: "8", in: tile)
        XCTAssertGreaterThan(eight, 50, "A single numeral must be much larger than the 15 pt word caption")
        XCTAssertGreaterThan(eight, min(tile.width, tile.height) * 0.65)

        let twenty = GlyphTile.fontSize(fitting: "20", in: tile)
        XCTAssertGreaterThan(twenty, 30, "Two-digit numerals should still fill most of the tile")
        XCTAssertLessThan(twenty, eight, "20 has to shrink a bit to fit both digits")

        let letter = GlyphTile.fontSize(fitting: "W", in: tile)
        XCTAssertGreaterThan(letter, 50, "A single letter should fill the tile the same way")
    }

    func testAlphabetLettersFillATileButTheArticleADoesNot() {
        XCTAssertTrue(GlyphTile.fillsTile("A", boardTitle: "ABCs"))
        XCTAssertTrue(GlyphTile.fillsTile("z", boardTitle: "Letters"))
        XCTAssertTrue(GlyphTile.fillsTile("8", boardTitle: nil), "numerals fill a tile on any board")
        XCTAssertFalse(GlyphTile.fillsTile("a", boardTitle: "Lunch"), "the article a is a word, not a letter tile")
        XCTAssertFalse(GlyphTile.fillsTile("I", boardTitle: "Home"), "the pronoun I keeps its picture off an alphabet board")
        XCTAssertTrue(GlyphTile.fillsTile("I", boardTitle: "ABCs"), "I on the alphabet board is the letter")
        XCTAssertFalse(GlyphTile.fillsTile("help", boardTitle: "ABCs"))
        XCTAssertFalse(GlyphTile.isSingleLetter("20"))
        XCTAssertTrue(GlyphTile.isSingleLetter("A"))
    }
}
