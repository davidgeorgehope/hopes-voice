import XCTest
@testable import BestWishes

@MainActor
final class AfterWordTests: XCTestCase {
    private func card(_ word: String, slug: String? = nil) -> Card {
        let slug = slug ?? word.lowercased()
        return Card(
            word: word,
            slug: slug,
            imageURL: "/v1/cards/\(slug)/image",
            audioURL: "/v1/cards/\(slug)/audio"
        )
    }

    private func makeStore() throws -> CardStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-after-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
    }

    private func seedTree(_ store: CardStore) {
        let juice = card("juice")
        let iceCream = card("ice cream", slug: "ice-cream")
        let want = card("want")
        let drinks = BoardFolder(id: "drinks", name: "Drinks", parentId: "food", memberSlugs: ["juice"])
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["ice-cream"])
        store.seedLocalBoard(cards: [juice, iceCream, want], folders: [food, drinks])
    }

    func testSettingsReturnHomeAlsoWorksOnTheDefaultBoard() throws {
        let store = try makeStore()
        seedTree(store)
        var settings = store.settings
        settings.returnHomeAfterSelection = true
        store.updateSettings(settings)
        store.openFolder(id: "food")
        XCTAssertEqual(store.currentFolderName, "Food")
        store.select(.word(card("ice cream", slug: "ice-cream")))
        XCTAssertTrue(store.isAtRoot, "Settings go-Home should apply on the default board")
        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["ice cream"])
    }

    func testStayOverridesReturnHome() throws {
        let store = try makeStore()
        seedTree(store)
        var settings = store.settings
        settings.returnHomeAfterSelection = true
        store.updateSettings(settings)
        store.setFollowUp(ButtonFollowUp(after: .stay), for: "ice-cream")
        store.openFolder(id: "food")
        store.select(.word(card("ice cream", slug: "ice-cream")))
        XCTAssertEqual(store.currentFolderName, "Food")
    }

    func testFolderJumpOpensThatFolder() throws {
        let store = try makeStore()
        seedTree(store)
        store.setFollowUp(ButtonFollowUp(after: .folder("food")), for: "want")
        XCTAssertTrue(store.isAtRoot)
        store.select(.word(card("want")))
        XCTAssertEqual(store.currentFolderName, "Food")
        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["want"])
    }

    func testBackGoesToTheParentFolder() throws {
        let store = try makeStore()
        seedTree(store)
        store.setFollowUp(ButtonFollowUp(after: .back), for: "juice")
        store.openFolder(id: "food")
        store.openFolder(id: "drinks")
        XCTAssertEqual(store.currentFolderName, "Drinks")
        store.select(.word(card("juice")))
        XCTAssertEqual(store.currentFolderName, "Food")
    }

    func testCoreAndRecentHonorAfterWord() throws {
        let store = try makeStore()
        seedTree(store)
        store.setFollowUp(ButtonFollowUp(after: .folder("food")), for: "want")
        store.tapCore(card("want"))
        XCTAssertEqual(store.currentFolderName, "Food")
        store.goHome()
        store.setFollowUp(ButtonFollowUp(after: .home), for: "ice-cream")
        store.openFolder(id: "food")
        store.tapRecent(card("ice cream", slug: "ice-cream"))
        XCTAssertTrue(store.isAtRoot)
    }

    func testHoldFollowUpJumpsAndLeavesWordFormsAloneWhenOff() throws {
        let store = try makeStore()
        seedTree(store)
        XCTAssertFalse(store.applyHoldFollowUp(for: "want"))
        store.setFollowUp(ButtonFollowUp(onHold: .folder("food")), for: "want")
        XCTAssertTrue(store.applyHoldFollowUp(for: "want"))
        XCTAssertEqual(store.currentFolderName, "Food")
    }

    func testFollowUpSurvivesReload() throws {
        let store = try makeStore()
        seedTree(store)
        store.setFollowUp(ButtonFollowUp(after: .folder("food"), onHold: .back), for: "want")
        store.reloadOverlaysFromDisk()
        XCTAssertEqual(store.followUp(for: "want").after, .folder("food"))
        XCTAssertEqual(store.followUp(for: "want").onHold, .back)
    }

    func testOldSyncDocWithoutFollowUpsStillDecodes() throws {
        let json = """
        {"format":"bestwishes.sync/v1","board":null,
         "overlays":{"hidden":["stop"],"order":{"":["a","b"]},"labels":{"more":"Again"},
          "positions":{"":{"more":{"row":1,"col":2}}},"speak":{},
          "styles":{"more":{"backgroundHex":"FFD0D0","borderHex":"1C1A17"}}},
         "images":{}}
        """
        let decoded = try JSONDecoder().decode(SyncDoc.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.overlays.followUps.isEmpty)
        XCTAssertEqual(decoded.overlays.styles["more"]?.backgroundHex, "FFD0D0")
        var local = decoded
        local.overlays.followUps = ["want": ButtonFollowUp(after: .home)]
        var remote = decoded
        remote.overlays.followUps = ["want": ButtonFollowUp(after: .stay), "eat": ButtonFollowUp(after: .back)]
        let merged = SyncDoc.merge(base: decoded, local: local, remote: remote)
        XCTAssertEqual(merged.overlays.followUps["want"]?.after, .home)
        XCTAssertEqual(merged.overlays.followUps["eat"]?.after, .back)
    }

    func testEditorDraftRoundTrip() throws {
        let store = try makeStore()
        seedTree(store)
        store.setFollowUp(ButtonFollowUp(after: .folder("food")), for: "want")
        var draft = store.draftForExisting(.word(card("want")), at: GridCoord(row: 0, col: 0))
        XCTAssertEqual(draft.afterWord, .folder("food"))
        draft.afterWord = .stay
        draft.holdAfterWord = .home
        store.applyEditorMetadata(draft, itemID: "want")
        XCTAssertEqual(store.followUp(for: "want").after, .stay)
        XCTAssertEqual(store.followUp(for: "want").onHold, .home)
    }
}
