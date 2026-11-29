import XCTest
@testable import BestWishes

final class SyncDocTests: XCTestCase {
    private func doc(labels: [String: String] = [:], hidden: [String] = [], images: [String: String] = [:]) -> SyncDoc {
        var d = SyncDoc()
        d.overlays.labels = labels
        d.overlays.hidden = hidden
        d.images = images
        return d
    }

    func testRemoteOnlyChangeWins() {
        let base = doc(labels: ["a": "one"])
        let merged = SyncDoc.merge(base: base, local: base, remote: doc(labels: ["a": "two"]))
        XCTAssertEqual(merged.overlays.labels, ["a": "two"])
    }

    func testLocalOnlyChangeIsKept() {
        let base = doc(labels: ["a": "one"])
        let merged = SyncDoc.merge(base: base, local: doc(labels: ["a": "mine"]), remote: base)
        XCTAssertEqual(merged.overlays.labels, ["a": "mine"])
    }

    func testEditsToDifferentKeysBothSurvive() {
        let base = doc(labels: ["a": "one", "b": "two"])
        let merged = SyncDoc.merge(
            base: base,
            local: doc(labels: ["a": "mine", "b": "two"]),
            remote: doc(labels: ["a": "one", "b": "theirs"])
        )
        XCTAssertEqual(merged.overlays.labels, ["a": "mine", "b": "theirs"])
    }

    func testSameKeyConflictLocalWins() {
        let base = doc(labels: ["a": "one"])
        let merged = SyncDoc.merge(base: base, local: doc(labels: ["a": "mine"]), remote: doc(labels: ["a": "theirs"]))
        XCTAssertEqual(merged.overlays.labels["a"], "mine")
    }

    func testRemoteDeleteRemovesKeyUnlessLocalChangedIt() {
        let base = doc(labels: ["a": "one", "b": "two"])
        let merged = SyncDoc.merge(base: base, local: base, remote: doc(labels: ["b": "two"]))
        XCTAssertEqual(merged.overlays.labels, ["b": "two"])
    }

    func testHiddenIsMergedAsASet() {
        let base = doc(hidden: ["x", "y"])
        let merged = SyncDoc.merge(
            base: base,
            local: doc(hidden: ["x", "y", "mine"]),
            remote: doc(hidden: ["y", "theirs"])
        )
        XCTAssertEqual(merged.overlays.hidden, ["mine", "theirs", "y"])
    }

    func testComingSoonIsMergedAsASet() {
        var base = SyncDoc(), local = SyncDoc(), remote = SyncDoc()
        base.overlays.comingSoon = ["x", "y"]
        local.overlays.comingSoon = ["x", "y", "mine"]
        remote.overlays.comingSoon = ["y", "theirs"]
        let merged = SyncDoc.merge(base: base, local: local, remote: remote)
        XCTAssertEqual(merged.overlays.comingSoon, ["mine", "theirs", "y"])
    }

    func testPositionsMergePerCell() {
        var base = SyncDoc(), local = SyncDoc(), remote = SyncDoc()
        base.overlays.positions = ["": ["a": GridCoord(row: 0, col: 0), "b": GridCoord(row: 0, col: 1)]]
        local.overlays.positions = ["": ["a": GridCoord(row: 2, col: 2), "b": GridCoord(row: 0, col: 1)]]
        remote.overlays.positions = ["": ["a": GridCoord(row: 0, col: 0), "b": GridCoord(row: 3, col: 3)]]
        let merged = SyncDoc.merge(base: base, local: local, remote: remote)
        XCTAssertEqual(merged.overlays.positions[""]?["a"], GridCoord(row: 2, col: 2))
        XCTAssertEqual(merged.overlays.positions[""]?["b"], GridCoord(row: 3, col: 3))
    }

    func testBoardRemoteWinsUnlessLocalChangedIt() {
        var base = SyncDoc(), local = SyncDoc(), remote = SyncDoc()
        base.board = .object(["v": .int(1)])
        local.board = base.board
        remote.board = .object(["v": .int(2)])
        XCTAssertEqual(SyncDoc.merge(base: base, local: local, remote: remote).board, remote.board)
        local.board = .object(["v": .int(3)])
        XCTAssertEqual(SyncDoc.merge(base: base, local: local, remote: remote).board, local.board)
    }

    func testIntegerValuedDoubleEqualsIntSoARoundTripIsNotAnEdit() {
        var a = SyncDoc(), b = SyncDoc()
        a.board = .object(["rate": .int(1)])
        b.board = .object(["rate": .double(1.0)])
        XCTAssertEqual(a, b)
        b.board = .object(["rate": .double(1.5)])
        XCTAssertNotEqual(a, b)
    }

    func testDecodesWhatTheServerSends() throws {
        let json = """
        {"format":"bestwishes.sync/v1","board":null,
         "overlays":{"hidden":["stop"],"order":{"":["a","b"]},"labels":{"more":"Again"},
          "positions":{"":{"more":{"row":1,"col":2}}},"speak":{},
          "styles":{"more":{"backgroundHex":"FFD0D0","borderHex":"1C1A17"}}},
         "images":{"more":"\(String(repeating: "a", count: 64))"}}
        """
        let decoded = try JSONDecoder().decode(SyncDoc.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.overlays.hidden, ["stop"])
        XCTAssertEqual(decoded.overlays.positions[""]?["more"], GridCoord(row: 1, col: 2))
        XCTAssertEqual(decoded.overlays.styles["more"]?.backgroundHex, "FFD0D0")
        XCTAssertTrue(decoded.overlays.followUps.isEmpty, "old sync docs without followUps still decode")
        XCTAssertTrue(decoded.overlays.recordings.isEmpty, "old sync docs without recordings still decode")
        XCTAssertTrue(decoded.overlays.comingSoon.isEmpty, "old sync docs without comingSoon still decode")
        XCTAssertNil(decoded.history, "old sync docs without history still decode")
        let again = try JSONDecoder().decode(SyncDoc.self, from: JSONEncoder().encode(decoded))
        XCTAssertEqual(again, decoded)
    }

    func testHistoryMergeUnionsByIdAndHonoursALocalClear() {
        let a = MessageHistoryItem(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000a")!, spokenAt: Date(timeIntervalSince1970: 1), parts: [.init(slug: "i", text: "I")])
        let b = MessageHistoryItem(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000b")!, spokenAt: Date(timeIntervalSince1970: 2), parts: [.init(slug: "want", text: "want")])
        var base = SyncDoc(), local = SyncDoc(), remote = SyncDoc()
        base.history = [a]
        local.history = [a, b]
        remote.history = [a]
        var merged = SyncDoc.merge(base: base, local: local, remote: remote)
        XCTAssertEqual(Set((merged.history ?? []).map(\.id)), [a.id, b.id])

        local.history = []
        merged = SyncDoc.merge(base: base, local: local, remote: remote)
        XCTAssertEqual(merged.history ?? [], [])

        var off = SyncDoc()
        off.history = nil
        remote.history = [a, b]
        merged = SyncDoc.merge(base: base, local: off, remote: remote)
        XCTAssertEqual(Set((merged.history ?? []).map(\.id)), [a.id, b.id], "a device not syncing history does not block the other")
    }
}
