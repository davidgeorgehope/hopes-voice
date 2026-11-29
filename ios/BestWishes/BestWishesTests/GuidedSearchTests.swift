import XCTest
@testable import BestWishes

@MainActor
final class GuidedSearchTests: XCTestCase {
    private func makeStore() throws -> CardStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-guide-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
    }

    func testWholeBoardSearchFindsAWordInAFolder() throws {
        let store = try makeStore()
        store.seedSearchTreeForTests()
        store.setSearchQuery("JUICE")
        let hits = store.searchHits
        XCTAssertEqual(hits.map(\.id), ["juice"])
        XCTAssertEqual(hits.first?.pathText, "Home › Food")
        XCTAssertEqual(hits.first?.pathIds, ["food"])
        XCTAssertFalse(hits.first!.isHidden)
    }

    func testHiddenHitsStayInTheListAndCanBeShown() throws {
        let store = try makeStore()
        store.seedSearchTreeForTests()
        store.setSearchQuery("daddy")
        let hit = try XCTUnwrap(store.searchHits.first)
        XCTAssertTrue(hit.isHidden)
        XCTAssertEqual(hit.id, "daddy")
        store.showHiddenSearchHit(hit)
        store.setSearchQuery("daddy")
        XCTAssertFalse(try XCTUnwrap(store.searchHits.first).isHidden)
        XCTAssertTrue(store.currentWordSlugs.contains("daddy") || store.cards.contains { $0.slug == "daddy" && !store.hiddenSlugs.contains("daddy") })
    }

    func testFormsAndPhrasesAndFoldersMatch() throws {
        let store = try makeStore()
        store.seedSearchTreeForTests()
        store.setSearchQuery("went")
        let form = try XCTUnwrap(store.searchHits.first { $0.kind == .form })
        XCTAssertEqual(form.spokenText, "went")
        XCTAssertEqual(form.targetId, "go")

        store.setSearchQuery("food")
        XCTAssertTrue(store.searchHits.contains { $0.kind == .folder && $0.targetId == "food" })

        store.setSearchQuery("want more")
        XCTAssertTrue(store.searchHits.contains { $0.kind == .phrase && $0.label.localizedCaseInsensitiveContains("want more") })
    }

    func testGuideStepsOpenEachFolderThenTheWord() throws {
        let store = try makeStore()
        store.seedSearchTreeForTests()
        store.setSearchQuery("juice")
        let hit = try XCTUnwrap(store.searchHits.first)
        let fromRoot = BoardFinder.guideSteps(to: hit, currentPath: [])
        XCTAssertEqual(fromRoot, [.openFolder(id: "food", name: "Food"), .tapWord(slug: "juice", word: "juice")])

        let fromElsewhere = BoardFinder.guideSteps(to: hit, currentPath: ["school"])
        XCTAssertEqual(fromElsewhere.first, .home)
        XCTAssertEqual(fromElsewhere.last, .tapWord(slug: "juice", word: "juice"))
    }

    func testGuideWalkAddsTheWordAndCanBeCancelled() throws {
        let store = try makeStore()
        store.seedSearchTreeForTests()
        store.messageBar.speakOnTap = false
        store.setSearchQuery("juice")
        let hit = try XCTUnwrap(store.searchHits.first)
        store.startGuide(for: hit)
        XCTAssertTrue(store.isGuidingSearch)
        XCTAssertEqual(store.searchQuery, "", "the board is shown for the walk")
        XCTAssertEqual(store.highlightIdForGuide(), "folder:food")
        XCTAssertTrue(store.isGuideDimmed("go"))
        XCTAssertFalse(store.isGuideDimmed("folder:food"))

        XCTAssertTrue(store.advanceGuide(ifMatching: "folder:food"))
        XCTAssertEqual(store.folderPath, ["food"])
        XCTAssertEqual(store.highlightIdForGuide(), "juice")

        XCTAssertTrue(store.advanceGuide(ifMatching: "juice"))
        XCTAssertFalse(store.isGuidingSearch)
        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["juice"])
    }

    func testRecentSearchesAreRecordedCappedAndCleared() throws {
        let store = try makeStore()
        store.seedSearchTreeForTests()
        store.setSearchQuery("juice")
        store.recordRecentSearch()
        store.setSearchQuery("go")
        store.recordRecentSearch()
        store.setSearchQuery("juice")
        store.recordRecentSearch()
        XCTAssertEqual(store.recentSearches.first, "juice")
        XCTAssertEqual(store.recentSearches, ["juice", "go"])

        for i in 0..<25 { store.recordRecentSearch("q\(i)") }
        XCTAssertEqual(store.recentSearches.count, BoardFinder.recentCap)
        store.clearRecentSearches()
        XCTAssertTrue(store.recentSearches.isEmpty)
    }

    func testChildSearchIsOffByDefault() throws {
        let store = try makeStore()
        XCTAssertFalse(store.settings.childCanSearchEnabled)
        store.setChildCanSearch(true)
        XCTAssertTrue(store.settings.childCanSearchEnabled)
    }
}
