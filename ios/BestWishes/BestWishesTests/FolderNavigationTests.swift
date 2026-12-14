import XCTest
@testable import BestWishes

@MainActor
final class FolderNavigationTests: XCTestCase {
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
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-folders-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        let player = SpeechPlayer()
        return CardStore(cache: cache, player: player)
    }

    private func seedTree(_ store: CardStore) {
        let juice = card("juice")
        let iceCream = card("ice cream", slug: "ice-cream")
        let want = card("want")
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["juice", "ice-cream"])
        store.seedLocalBoard(cards: [juice, iceCream, want], folders: [food])
    }

    func testOpenFolderShowsOnlyMembersThenBackAndHome() throws {
        let store = try makeStore()
        seedTree(store)

        XCTAssertTrue(store.isAtRoot)
        XCTAssertNil(store.currentFolderName)
        XCTAssertEqual(store.currentFolderIds, ["food"])
        XCTAssertEqual(store.currentWordSlugs, ["want"])
        XCTAssertFalse(store.currentWordSlugs.contains("juice"))
        XCTAssertFalse(store.currentWordSlugs.contains("ice-cream"))

        guard case .folder(let folder) = store.currentItems.first(where: \.isFolder) else {
            XCTFail("root board must include a folder cell")
            return
        }
        XCTAssertEqual(folder.id, "food")
        XCTAssertEqual(folder.name, "Food")

        store.openFolder(folder)

        XCTAssertFalse(store.isAtRoot)
        XCTAssertEqual(store.currentFolderName, "Food")
        XCTAssertEqual(Set(store.currentWordSlugs), Set(["juice", "ice-cream"]))
        XCTAssertFalse(store.currentWordSlugs.contains("want"))
        XCTAssertTrue(store.currentFolderIds.isEmpty)

        store.goBack()
        XCTAssertTrue(store.isAtRoot)
        XCTAssertNil(store.currentFolderName)
        XCTAssertEqual(store.currentFolderIds, ["food"])
        XCTAssertEqual(store.currentWordSlugs, ["want"])

        store.openFolder(id: "food")
        XCTAssertEqual(store.currentFolderName, "Food")
        store.goHome()
        XCTAssertTrue(store.isAtRoot)
        XCTAssertNil(store.currentFolderName)
        XCTAssertEqual(store.currentFolderIds, ["food"])
        XCTAssertEqual(store.currentWordSlugs, ["want"])
    }

    func testTapWordAppendsTapFolderDoesNot() throws {
        let store = try makeStore()
        seedTree(store)
        XCTAssertTrue(store.strip.isEmpty)

        guard case .folder(let folder) = store.currentItems.first(where: \.isFolder) else {
            XCTFail("root board must include a folder cell")
            return
        }
        let stripBeforeFolder = store.strip.slugs
        store.select(.folder(folder))
        XCTAssertEqual(store.strip.slugs, stripBeforeFolder)
        XCTAssertEqual(store.currentFolderName, "Food")

        guard case .word(let juice) = store.currentItems.first(where: {
            if case .word(let card) = $0 { return card.slug == "juice" }
            return false
        }) else {
            XCTFail("Food folder must show juice")
            return
        }
        store.select(.word(juice))
        XCTAssertEqual(store.strip.slugs, ["juice"])
        XCTAssertEqual(store.currentFolderName, "Food")
    }

    func testFolderBackDoesNotBackspaceStripAndStripBackDoesNotLeaveFolder() throws {
        let store = try makeStore()
        seedTree(store)

        guard case .word(let want) = store.currentItems.first(where: {
            if case .word(let card) = $0 { return card.slug == "want" }
            return false
        }) else {
            XCTFail("root must show want")
            return
        }
        store.select(.word(want))
        XCTAssertEqual(store.strip.slugs, ["want"])

        store.openFolder(id: "food")
        XCTAssertEqual(store.currentFolderName, "Food")
        XCTAssertEqual(store.strip.slugs, ["want"])

        store.goBack()
        XCTAssertTrue(store.isAtRoot)
        XCTAssertEqual(store.strip.slugs, ["want"])

        store.openFolder(id: "food")
        store.backspaceStrip()
        XCTAssertTrue(store.strip.isEmpty)
        XCTAssertEqual(store.currentFolderName, "Food")
        XCTAssertFalse(store.isAtRoot)
    }

    func testIntegrateNewCardLandsOnCurrentFolder() throws {
        let store = try makeStore()
        seedTree(store)
        store.openFolder(id: "food")
        XCTAssertEqual(store.currentFolderName, "Food")

        let apple = card("apple")
        store.integrateNewCard(apple)

        XCTAssertTrue(store.currentWordSlugs.contains("apple"))
        XCTAssertTrue(store.currentWordSlugs.contains("juice"))
        XCTAssertFalse(store.currentWordSlugs.contains("want"))

        store.goHome()
        XCTAssertFalse(store.currentWordSlugs.contains("apple"))
        XCTAssertEqual(store.currentWordSlugs, ["want"])
        XCTAssertEqual(store.currentFolderIds, ["food"])
    }

    func testGroupingSurvivesReloadFromCache() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-folders-persist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)

        let first = CardStore(cache: cache, player: SpeechPlayer())
        seedTree(first)
        XCTAssertEqual(first.currentFolderIds, ["food"])

        let reopened = CardStore(cache: cache, player: SpeechPlayer())
        XCTAssertEqual(reopened.grouping.folder(id: "food")?.name, "Food")
        XCTAssertEqual(reopened.grouping.folder(id: "food")?.memberSlugs, ["juice", "ice-cream"])
    }

    /// tests/shared/cases/relaunch-restore.json (#195): a relaunch restores every saved folder stop that still exists,
    /// including stops an after-word jump made. The same data Android checks in RelaunchRestoreCasesTest.
    func testSharedRelaunchRestoreCases() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/relaunch-restore.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let folderSpecs = shared["folders"] as! [[String: Any?]]
        func boardFolders(_ listed: Set<String>) -> [BoardFolder] {
            folderSpecs.compactMap { spec -> BoardFolder? in
                let id = spec["id"] as! String
                guard listed.contains(id) else { return nil }
                return BoardFolder(id: id, name: "Folder \(id)", parentId: spec["parent"] as? String, memberSlugs: ["word-\(id)"])
            }
        }
        let allIds = Set(folderSpecs.map { $0["id"] as! String })
        let cases = shared["cases"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(cases.count, 5)
        for c in cases {
            let id = c["id"] as! String
            let root = try freshRoot()
            var store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
            store.seedLocalBoard(cards: [card("hello"), card("word-a"), card("word-b")], folders: boardFolders(allIds))
            for folder in allIds {
                store.setFollowUp(ButtonFollowUp(after: .folder(folder)), for: "jump-\(folder)")
            }
            for step in c["steps"] as! [[String: Any]] {
                if let folder = step["open"] as? String {
                    let cell = store.currentItems.compactMap { item -> BoardFolder? in
                        if case .folder(let f) = item, f.id == folder { return f }
                        return nil
                    }.first
                    store.select(.folder(try XCTUnwrap(cell, "\(id): folder \(folder) is not on the open board")))
                } else if let folder = step["jump"] as? String {
                    store.applyAfterWord(for: "jump-\(folder)")
                } else if step["back"] != nil {
                    store.goBack()
                } else {
                    XCTFail("\(id): unknown step \(step)")
                }
            }
            XCTAssertEqual(store.folderPath, c["path"] as? [String], "\(id): open path")
            DeferredWrites.flush()
            let cache = AssetCache(root: root)
            XCTAssertEqual(cache.loadFolderPath(for: store.activeProfile), c["path"] as? [String], "\(id): saved path")
            let after = (c["folders_after"] as? [String]).map(Set.init) ?? allIds
            cache.saveGrouping(BoardGrouping(folders: boardFolders(after)))
            store = CardStore(cache: cache, player: SpeechPlayer())
            let restored = c["restored"] as! [String]
            XCTAssertEqual(store.folderPath, restored, "\(id): restored path")
            XCTAssertEqual(store.isAtRoot, restored.isEmpty, id)
            XCTAssertEqual(store.currentFolderName, restored.last.map { "Folder \($0)" }, id)
        }
    }

    // MARK: Counterexamples from docs/models/navigation.tla (#151)

    private func freshRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-nav-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    /// Rule CurrentFolderExists. Model path: open a folder, grouping file becomes unreadable, relaunch.
    func testUnreadableGroupingFileDoesNotKeepASavedFolderPath() throws {
        let root = try freshRoot()
        let cache = AssetCache(root: root)
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: [])
        cache.saveGrouping(BoardGrouping(folders: [food]))
        cache.saveFolderPath(["food"], for: .child1)
        DeferredWrites.flush()
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        let groupingFile = try XCTUnwrap(files.first { $0.lastPathComponent == "grouping.json" })
        try Data([0xFF, 0x00, 0x7B]).write(to: groupingFile)

        let relaunched = CardStore(cache: cache, player: SpeechPlayer())

        XCTAssertTrue(relaunched.isAtRoot || relaunched.currentFolder != nil,
                      "path \(relaunched.folderPath) points at a folder that is not on the board")
    }

    /// Rule CurrentFolderExists. Model path: refresh starts at Home, a folder is opened,
    /// the server then lists no folders at all and the refresh applies that.
    func testBoardWithNoFoldersDropsTheDeletedFolderFromThePath() throws {
        let store = try makeStore()
        seedTree(store)
        store.openFolder(id: "food")
        XCTAssertEqual(store.folderPath, ["food"])

        let noFolders = try JSONDecoder().decode(
            BoardResponse.self,
            from: Data(#"{"items":[],"folder_id":null,"count":0}"#.utf8)
        )
        store.applyBoard(noFolders)

        XCTAssertTrue(store.isAtRoot || store.currentFolder != nil,
                      "path \(store.folderPath) points at a folder that is not on the board")
    }

    /// Rule CurrentFolderExists. Model path: two refreshes start, the first brings a new folder,
    /// you open it, then the second one fails and puts the old folder list back.
    func testFailedSlowRefreshDoesNotUndoANewFolderYouAreInside() async throws {
        let board = Data(#"{"items":[{"kind":"folder","slug":"food","word":"Food","image_url":"/assets/food/image.png","name":"Food","children":[]}],"folder_id":null,"count":1}"#.utf8)
        StagedURLProtocol.reset(script: [
            .init(delay: 0.25, body: board),
            .init(delay: 0.6, body: nil),
        ])
        defer { StagedURLProtocol.reset(script: []) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StagedURLProtocol.self]
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 4
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let api = APIClient(baseURL: URL(string: "https://hopes.test")!, session: session)
        let store = CardStore(api: api, cache: AssetCache(root: try freshRoot()), player: SpeechPlayer(), thumbnails: ThumbnailCache())

        let first = Task { await store.refresh() }
        try await Task.sleep(for: .milliseconds(80))
        let second = Task { await store.refresh() }
        for _ in 0..<60 where store.grouping.folder(id: "food") == nil {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNotNil(store.grouping.folder(id: "food"), "the first refresh should have brought the folder")
        store.openFolder(id: "food")
        await first.value
        await second.value

        XCTAssertTrue(store.isAtRoot || store.currentFolder != nil,
                      "path \(store.folderPath) points at a folder that is not on the board")
    }
}

/// Answers the Nth request with the Nth scripted step: a board after a delay, or a failure after a delay.
/// Requests past the script fail at once.
final class StagedURLProtocol: URLProtocol {
    struct Step {
        var delay: Double
        var body: Data?
    }

    nonisolated(unsafe) private static var script: [Step] = []
    nonisolated(unsafe) private static var arrivals = 0
    private static let lock = NSLock()

    static func reset(script: [Step]) {
        lock.withLock {
            Self.script = script
            arrivals = 0
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let step: Step? = Self.lock.withLock {
            defer { Self.arrivals += 1 }
            return Self.arrivals < Self.script.count ? Self.script[Self.arrivals] : nil
        }
        let url = request.url ?? URL(string: "https://hopes.test")!
        nonisolated(unsafe) let me = self
        DispatchQueue.global().asyncAfter(deadline: .now() + (step?.delay ?? 0)) {
            if let body = step?.body {
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["ETag": "\"v1\""])!
                me.client?.urlProtocol(me, didReceive: response, cacheStoragePolicy: .notAllowed)
                me.client?.urlProtocol(me, didLoad: body)
                me.client?.urlProtocolDidFinishLoading(me)
            } else {
                me.client?.urlProtocol(me, didFailWithError: URLError(.notConnectedToInternet))
            }
        }
    }

    override func stopLoading() {}
}
