import XCTest
@testable import BestWishes

/// Starter levels shrink the core-word home, "Show a few more words" grows it, and
/// coming-soon buttons stay in their seats, dimmed, without being tappable.
@MainActor
final class StarterVocabTests: XCTestCase {
    private func makeStore() throws -> CardStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-starter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
        let toys = BoardFolder(id: "toys", name: "Toys", parentId: nil, memberSlugs: ["car"])
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: [])
        let car = Card(word: "car", slug: "car", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [car], folders: [toys, food])
        store.messageBar.speakOnTap = false
        return store
    }

    private func kidIDs(_ store: CardStore) -> [String] {
        store.slots(rows: 8, columns: 6, editing: false).compactMap { slot -> String? in
            switch slot {
            case .item(let item, _), .comingSoon(let item, _): return item.id
            default: return nil
            }
        }
    }

    private func shownIDs(_ store: CardStore) -> [String] {
        store.slots(rows: 8, columns: 6, editing: false).compactMap { slot -> String? in
            if case .item(let item, _) = slot { return item.id }
            return nil
        }
    }

    func testAFewWordsShowsTwelveAndKeepsLaterSeatsComingSoon() throws {
        let store = try makeStore()
        store.applyStarterBoard(.aFewWords, style: .comingSoon)

        XCTAssertEqual(store.homeLayout, .coreWords)
        let shown = shownIDs(store)
        XCTAssertEqual(shown.count, 12)
        XCTAssertEqual(shown, store.coreHomeAllItems.prefix(12).map(\.id))
        XCTAssertEqual(shown.first, "core:i")
        XCTAssertEqual(shown[5], "core:stop")

        let coming = store.slots(rows: 8, columns: 6, editing: false).filter(\.isComingSoon)
        XCTAssertEqual(coming.count, store.coreHomeAllItems.count - 12, "the rest stay in their seats, dimmed")
        XCTAssertTrue(coming.contains { $0.item?.id == "core:my" })
        XCTAssertTrue(coming.contains { $0.item?.id == "folder:toys" })

        // Tapping a coming-soon word does nothing.
        guard case .comingSoon(let later, _) = coming.first(where: { $0.item?.id == "core:my" }) else {
            return XCTFail("my should be coming soon")
        }
        store.select(later)
        XCTAssertTrue(store.strip.chips.isEmpty)

        // A shown word still speaks.
        guard case .word(let iCard) = store.coreHomeAllItems[0] else { return XCTFail("no I") }
        store.select(.word(iCard))
        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["I"])
    }

    func testShowMoreRevealsTheNextGroupAndKeepsThem() throws {
        let store = try makeStore()
        store.applyStarterBoard(.aFewWords, style: .comingSoon)
        XCTAssertTrue(store.canShowMoreWords)
        XCTAssertTrue(store.showAFewMoreWords())
        XCTAssertEqual(shownIDs(store).count, 24)
        XCTAssertEqual(store.settings.resolvedStarterBoard, .coreWords)

        XCTAssertTrue(store.showAFewMoreWords())
        XCTAssertEqual(shownIDs(store).count, 36, "all core words, folders still coming soon")
        XCTAssertFalse(shownIDs(store).contains { $0.hasPrefix("folder:") })

        XCTAssertTrue(store.showAFewMoreWords())
        let shown = shownIDs(store)
        XCTAssertTrue(shown.contains("folder:toys"))
        XCTAssertTrue(shown.contains("folder:food"))
        XCTAssertEqual(store.settings.resolvedStarterBoard, .coreAndFolders)
        XCTAssertFalse(store.canShowMoreWords)
        XCTAssertFalse(store.showAFewMoreWords())
    }

    func testHiddenStarterLeavesEmptySeatsOnTheChildBoard() throws {
        let store = try makeStore()
        store.applyStarterBoard(.aFewWords, style: .hidden)
        XCTAssertEqual(shownIDs(store).count, 12)
        XCTAssertEqual(kidIDs(store).count, 12, "hidden words are gone, not dimmed")
        let childHelp = store.slots(rows: 8, columns: 6, editing: false).first { $0.coord == GridCoord(row: 2, col: 0) }
        guard case .empty? = childHelp else { return XCTFail("my's seat should be empty for the child") }
        let editHelp = store.slots(rows: 8, columns: 6, editing: true).first { $0.coord == GridCoord(row: 2, col: 0) }
        guard case .hidden(let item, _)? = editHelp else { return XCTFail("my stays dimmed in Edit") }
        XCTAssertEqual(item.id, "core:my")
    }

    func testDefaultBoardIsUnchangedUntilAStarterIsChosen() throws {
        let store = try makeStore()
        store.setHomeLayout(.coreWords)
        XCTAssertEqual(store.settings.starterBoard, nil)
        XCTAssertEqual(shownIDs(store).count, store.coreHomeAllItems.count)
        XCTAssertTrue(store.slots(rows: 8, columns: 6, editing: false).allSatisfy { !$0.isComingSoon && !$0.isHidden })
    }

    func testComingSoonSurvivesAReloadAndABackup() throws {
        let store = try makeStore()
        store.applyStarterBoard(.aFewWords, style: .comingSoon)
        let cache = store.cache
        let reloaded = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: cache, player: SpeechPlayer())
        XCTAssertEqual(reloaded.comingSoonSlugs, store.comingSoonSlugs)
        XCTAssertEqual(reloaded.settings.resolvedStarterBoard, .aFewWords)

        let data = try VocabularyBackupIO.encode(VocabularyBackupIO.make(cache: cache))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-starter-restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let fresh = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
        try fresh.restoreBackup(data)
        XCTAssertEqual(fresh.comingSoonSlugs, store.comingSoonSlugs)
        XCTAssertEqual(fresh.settings.resolvedStarterBoard, .aFewWords)
    }
}
