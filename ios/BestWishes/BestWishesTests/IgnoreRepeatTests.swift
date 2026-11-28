import XCTest
@testable import BestWishes

@MainActor
final class IgnoreRepeatTests: XCTestCase {
    private func makeStore() throws -> (CardStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-repeat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
        return (store, root)
    }

    func testOffByDefaultEveryTapCounts() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let t = Date()
        XCTAssertTrue(store.acceptTouch(at: t))
        XCTAssertTrue(store.acceptTouch(at: t.addingTimeInterval(0.05)))
    }

    func testTapsInsideTheWaitAreIgnoredAndDontRestartIt() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        store.settings.ignoreRepeatSeconds = 1
        let t = Date()
        XCTAssertTrue(store.acceptTouch(at: t))
        XCTAssertFalse(store.acceptTouch(at: t.addingTimeInterval(0.3)))
        XCTAssertFalse(store.acceptTouch(at: t.addingTimeInterval(0.9)), "an ignored tap doesn't restart the wait")
        XCTAssertTrue(store.acceptTouch(at: t.addingTimeInterval(1.05)))
    }

    func testSettingSurvivesARoundTripAndOldSettingsAreOff() throws {
        var settings = ProfileSettings.default
        settings.ignoreRepeatSeconds = 1.5
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(ProfileSettings.self, from: data).ignoreRepeatSeconds, 1.5)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(ProfileSettings.default)) as? [String: Any])
        json.removeValue(forKey: "ignoreRepeatSeconds")
        let old = try JSONDecoder().decode(ProfileSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.ignoreRepeatSeconds)
    }
}
