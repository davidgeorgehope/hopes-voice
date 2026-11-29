import XCTest
@testable import BestWishes

@MainActor
final class BoardMultiEditTests: XCTestCase {
    private func card(_ word: String, slug: String? = nil) -> Card {
        let slug = slug ?? word.lowercased()
        return Card(word: word, slug: slug, imageURL: "/v1/cards/\(slug)/image", audioURL: "/v1/cards/\(slug)/audio")
    }

    private func makeStore() throws -> CardStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-multi-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
    }

    private func seed(_ store: CardStore) {
        let juice = card("juice")
        let eat = card("eat")
        let want = card("want")
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["juice"])
        store.seedLocalBoard(cards: [juice, eat, want], folders: [food])
    }

    func testHideShowAndUndo() throws {
        let store = try makeStore()
        seed(store)
        XCTAssertTrue(store.currentWordSlugs.contains("eat"))
        store.hideItems(["eat", "want"])
        XCTAssertFalse(store.currentWordSlugs.contains("eat"))
        XCTAssertFalse(store.currentWordSlugs.contains("want"))
        store.undoMultiEdit()
        XCTAssertTrue(store.currentWordSlugs.contains("eat"))
        XCTAssertTrue(store.currentWordSlugs.contains("want"))
    }

    func testRecolorKeepsBorderAndUndoRestores() throws {
        let store = try makeStore()
        seed(store)
        store.setStyle(CellStyle(backgroundHex: "FFD966", borderHex: "1C1A17"), for: "eat")
        store.recolorItems(["eat", "want"], backgroundHex: "6FA8DC")
        XCTAssertEqual(store.style(forCard: "eat").backgroundHex, "6FA8DC")
        XCTAssertEqual(store.style(forCard: "eat").borderHex, "1C1A17")
        XCTAssertEqual(store.style(forCard: "want").backgroundHex, "6FA8DC")
        store.undoMultiEdit()
        XCTAssertEqual(store.style(forCard: "eat").backgroundHex, "FFD966")
        XCTAssertNotEqual(store.style(forCard: "want").backgroundHex, "6FA8DC")
    }

    func testMoveWordsIntoAFolderThenUndo() throws {
        let store = try makeStore()
        seed(store)
        XCTAssertTrue(store.isAtRoot)
        XCTAssertTrue(store.currentWordSlugs.contains("eat"))
        store.moveItems(["eat"], toFolder: "food")
        XCTAssertFalse(store.currentWordSlugs.contains("eat"))
        store.openFolder(id: "food")
        XCTAssertTrue(store.currentWordSlugs.contains("eat"))
        XCTAssertTrue(store.currentWordSlugs.contains("juice"))
        store.undoMultiEdit()
        XCTAssertFalse(store.currentWordSlugs.contains("eat"))
        store.goHome()
        XCTAssertTrue(store.currentWordSlugs.contains("eat"))
    }

    func testCopyIntoAFolderLeavesTheOriginalAndPlacesTheCopy() throws {
        let store = try makeStore()
        seed(store)
        store.copyItems(["eat"])
        XCTAssertFalse(store.clipboard.isEmpty)
        store.openFolder(id: "food")
        let placed = store.pasteClipboard(rows: 4, columns: 4)
        XCTAssertEqual(placed, 1)
        XCTAssertTrue(store.currentWordSlugs.contains("eat"))
        XCTAssertTrue(store.currentWordSlugs.contains("juice"))
        store.goHome()
        // eat was ungrouped; adding it to a folder takes it off Home.
        XCTAssertFalse(store.currentWordSlugs.contains("eat"))
    }

    func testCopyWithinFoldersKeepsBothMemberships() throws {
        let store = try makeStore()
        seed(store)
        let drinks = BoardFolder(id: "drinks", name: "Drinks", parentId: nil, memberSlugs: [])
        store.seedLocalBoard(
            cards: [card("juice"), card("eat"), card("want")],
            folders: [
                BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["juice"]),
                drinks,
            ]
        )
        store.openFolder(id: "food")
        store.copyItems(["juice"])
        store.goHome()
        store.openFolder(id: "drinks")
        _ = store.pasteClipboard(rows: 4, columns: 4)
        XCTAssertTrue(store.currentWordSlugs.contains("juice"))
        store.goHome()
        store.openFolder(id: "food")
        XCTAssertTrue(store.currentWordSlugs.contains("juice"), "copy keeps the word in the original folder")
    }

    func testPasteAppliesStyleToTheOtherProfile() throws {
        let store = try makeStore()
        seed(store)
        store.setStyle(CellStyle(backgroundHex: "F4CCCC", borderHex: "1C1A17"), for: "want")
        store.copyItems(["want"])
        store.switchToProfile(.child2)
        XCTAssertNil(store.styleOverlays["want"], "color overlays are per profile")
        _ = store.pasteClipboard(rows: 4, columns: 4)
        XCTAssertEqual(store.styleOverlays["want"]?.backgroundHex, "F4CCCC")
        XCTAssertFalse(store.hiddenSlugs.contains("want"))
    }

    func testCannotMoveAFolderIntoItself() throws {
        let store = try makeStore()
        seed(store)
        XCTAssertFalse(store.canMoveFolder("food", to: "food"))
        store.moveItems(["folder:food"], toFolder: "food")
        XCTAssertEqual(store.grouping.folder(id: "food")?.parentId, nil)
    }

    func testNextEmptyCoordsSkipsOccupiedCells() throws {
        let store = try makeStore()
        seed(store)
        store.place(id: "eat", at: GridCoord(row: 0, col: 0))
        store.place(id: "want", at: GridCoord(row: 0, col: 1))
        let coords = store.nextEmptyCoords(count: 2, rows: 2, columns: 2)
        XCTAssertEqual(coords.count, 2)
        XCTAssertFalse(coords.contains(GridCoord(row: 0, col: 0)))
        XCTAssertFalse(coords.contains(GridCoord(row: 0, col: 1)))
    }
}
