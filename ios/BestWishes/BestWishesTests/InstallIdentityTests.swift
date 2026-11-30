import XCTest
@testable import BestWishes

final class InstallIdentityTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    private var root: URL!

    override func setUpWithError() throws {
        suite = "InstallIdentityTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        root = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    func testBrandNewInstallGetsStarterAndKeepsItsID() {
        let first = InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:])
        XCTAssertEqual(first.seed, .starter)
        XCTAssertNotNil(UUID(uuidString: first.id))
        XCTAssertEqual(first.headers, ["X-Install-ID": first.id])
        let again = InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:])
        XCTAssertEqual(again, first, "the ID survives relaunches")
    }

    func testUpgradeWithASavedBoardKeepsTheLegacyBoard() throws {
        try Data("[]".utf8).write(to: root.appendingPathComponent("cards.json"))
        let identity = InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:])
        XCTAssertEqual(identity.seed, .legacy)
        XCTAssertEqual(identity.headers["X-Board-Seed"], "legacy")
        XCTAssertEqual(identity.headers["X-Install-ID"], identity.id)
    }

    func testUpgradeWithOnlyAnImportedBoardKeepsTheLegacyBoard() throws {
        try Data("{}".utf8).write(to: root.appendingPathComponent("import-child1.json"))
        XCTAssertEqual(InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:]).seed, .legacy)
    }

    func testUpgradeWithOnlyProfileSettingsKeepsTheLegacyBoard() {
        defaults.set("child2", forKey: ProfileStore.defaultsKey)
        XCTAssertEqual(InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:]).seed, .legacy)
    }

    func testFilesWrittenAfterFirstLaunchDoNotFlipANewInstall() throws {
        let first = InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:])
        try Data("[]".utf8).write(to: root.appendingPathComponent("cards.json"))
        XCTAssertEqual(InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:]), first)
    }

    func testUITestEnvironmentUsesASeparateLegacyBoard() {
        let stored = InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: [:])
        let test = InstallIdentity.resolve(defaults: defaults, cacheRoot: root, environment: ["HV_TEST_BOARD_SEED": "legacy"])
        XCTAssertEqual(test.seed, .legacy)
        XCTAssertEqual(test.id, stored.id + "-legacy")
    }

    func testAPIClientSendsInstallHeadersOnEveryRequest() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HeaderCapture.self]
        let api = APIClient(baseURL: URL(string: "https://example.test")!, session: URLSession(configuration: config),
                            installHeaders: ["X-Install-ID": "abc-123-install-0000", "X-Board-Seed": "legacy"])
        HeaderCapture.seen = []
        _ = try? await api.fetchBoard()
        _ = try? await api.createCard(word: "milk")
        _ = try? await api.deleteCard(slug: "milk")
        XCTAssertEqual(HeaderCapture.seen.count, 3)
        for headers in HeaderCapture.seen {
            XCTAssertEqual(headers["X-Install-ID"], "abc-123-install-0000")
            XCTAssertEqual(headers["X-Board-Seed"], "legacy")
        }
    }

    func testStarterPackShipsAllCoreWordsWithPictureAndVoice() throws {
        let board = try XCTUnwrap(StarterPack.board(in: Bundle(for: CardStore.self)))
        XCTAssertEqual(board.items.map(\.word), CoreWords.words)
        let dir = try XCTUnwrap(StarterPack.directory(in: Bundle(for: CardStore.self)))
        for item in board.items {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(item.slug).png").path), item.slug)
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(item.slug).mp3").path), item.slug)
            XCTAssertEqual(item.imageURL, "/assets/\(item.slug)/image.png")
        }
    }

    func testStarterAssetsInstallIntoAnEmptyCacheWithoutOverwriting() throws {
        let cache = AssetCache(root: root)
        let board = try XCTUnwrap(StarterPack.board(in: Bundle(for: CardStore.self)))
        try FileManager.default.createDirectory(at: cache.directory(for: "i"), withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: cache.imageURL(for: "i"))
        let ready = StarterPack.installAssets(for: board, into: cache, bundle: Bundle(for: CardStore.self))
        XCTAssertEqual(ready.count, 36)
        XCTAssertEqual(try String(contentsOf: cache.imageURL(for: "i"), encoding: .utf8), "mine")
        XCTAssertTrue(cache.hasAudio("where"))
    }
}

private final class HeaderCapture: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var seen: [[String: String]] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.seen.append(request.allHTTPHeaderFields ?? [:])
        let response = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
