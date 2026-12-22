import XCTest
@testable import BestWishes

/// Imported boards drop fully empty rows at the top for display only (#213).
final class EmptyTopRowsTests: XCTestCase {
    private func grid(rows: Int, cols: Int, filled: [(Int, Int)]) -> [BoardSlot] {
        var slots: [BoardSlot] = []
        for row in 0..<rows {
            for col in 0..<cols {
                let coord = GridCoord(row: row, col: col)
                if filled.contains(where: { $0.0 == row && $0.1 == col }) {
                    slots.append(.item(.word(Card(word: "r\(row)c\(col)", slug: "r\(row)c\(col)", imageURL: "", audioURL: "")), coord))
                } else {
                    slots.append(.empty(coord))
                }
            }
        }
        return slots
    }

    func testDropsOnlyEmptyRowsAtTheTop() {
        // "I want" pattern: 4x6 with buttons only in rows 2 and 3.
        let slots = grid(rows: 4, cols: 6, filled: [(2, 0), (2, 5), (3, 1)])
        let out = BoardSlot.droppingEmptyTopRows(slots)
        XCTAssertEqual((out.map(\.coord.row).max() ?? -1) + 1, 2)
        let placed = out.compactMap { slot -> String? in
            guard slot.item != nil else { return nil }
            return "\(slot.coord.row),\(slot.coord.col)"
        }
        XCTAssertEqual(placed, ["0,0", "0,5", "1,1"], "buttons keep their column and move up together")
        XCTAssertEqual(out.count, 12)
    }

    func testKeepsBoardsThatStartAtTheTopAndEmptyRowsInside() {
        let slots = grid(rows: 5, cols: 3, filled: [(0, 1), (2, 0), (4, 2)])
        XCTAssertEqual(BoardSlot.droppingEmptyTopRows(slots), slots)
        // Empty row 1 sits between used rows, so it stays after the top row is dropped.
        let gap = grid(rows: 3, cols: 2, filled: [(1, 0), (2, 1)])
        let out = BoardSlot.droppingEmptyTopRows(gap)
        XCTAssertEqual(out.count, 4)
        XCTAssertNil(out.first { $0.coord.row == 0 && $0.coord.col == 1 }?.item)
        XCTAssertNotNil(out.first { $0.coord.row == 1 && $0.coord.col == 1 }?.item)
    }

    func testEmptyBoardIsUnchanged() {
        let slots = grid(rows: 2, cols: 2, filled: [])
        XCTAssertEqual(BoardSlot.droppingEmptyTopRows(slots), slots)
    }
}
