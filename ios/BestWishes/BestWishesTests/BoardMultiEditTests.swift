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

/// tests/shared/cases/multi-edit-move-copy.json (#175): the same cases Android MultiEditMoveCopyCasesTest checks.
extension BoardMultiEditTests {
    private func ids(_ store: CardStore) -> [String] { store.currentItemIDs }

    func testSharedMultiEditMoveCopyCases() async throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/multi-edit-move-copy.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let cases = shared["cases"] as! [[String: Any]]
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let id = c["id"] as! String
            let store = try makeStore()
            store.seedLocalBoard(
                cards: [card("juice"), card("ice-cream"), card("want")],
                folders: [
                    BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["juice", "ice-cream"]),
                    BoardFolder(id: "drinks", name: "Drinks", parentId: nil, memberSlugs: []),
                ]
            )
            func go(_ board: String) {
                store.goHome()
                if board != "home" { store.openFolder(id: board) }
            }
            for step in c["steps"] as! [[String: Any]] {
                switch step["do"] as! String {
                case "open": go(step["board"] as! String)
                case "copy": store.copyItems(step["ids"] as! [String])
                case "paste": _ = store.pasteClipboard(rows: 4, columns: 6)
                case "move":
                    let to = step["to"] as! String
                    store.moveItems(step["ids"] as! [String], toFolder: to == "home" ? nil : to)
                default: XCTFail("\(id): unknown step")
                }
            }
            func check(_ expect: [String: [String: [String]]], _ phase: String) {
                for (board, rules) in expect {
                    go(board)
                    let shown = ids(store)
                    for want in rules["present"] ?? [] {
                        XCTAssertTrue(shown.contains(want), "\(id) \(phase): \(board) should show \(want), shows \(shown)")
                    }
                    for unwanted in rules["absent"] ?? [] {
                        XCTAssertFalse(shown.contains(unwanted), "\(id) \(phase): \(board) should not show \(unwanted), shows \(shown)")
                    }
                }
            }
            check(c["expect"] as! [String: [String: [String]]], "after")
            if let undo = c["undo_expect"] as? [String: [String: [String]]] {
                store.undoMultiEdit()
                check(undo, "after undo")
            }
        }
    }
}
