import Foundation
import SwiftUI

/// A stable cell on a fixed AAC grid. Row and column are 0-based, top-left origin.
struct GridCoord: Hashable, Codable, Sendable {
    var row: Int
    var col: Int

    func isInside(rows: Int, columns: Int) -> Bool {
        row >= 0 && col >= 0 && row < rows && col < columns
    }

    static func rowMajor(index: Int, columns: Int) -> GridCoord {
        let columns = max(columns, 1)
        return GridCoord(row: index / columns, col: index % columns)
    }

    func index(columns: Int) -> Int {
        row * max(columns, 1) + col
    }
}

extension BoardSlot {
    /// Display-only: drop fully empty rows at the top of an imported board so the first row
    /// with a button becomes the top row (#213). Columns, empty rows between used rows and
    /// empty rows below the content stay as saved. The saved board is never changed.
    static func droppingEmptyTopRows(_ slots: [BoardSlot]) -> [BoardSlot] {
        guard let firstUsed = slots.filter({ $0.item != nil }).map({ $0.coord.row }).min(), firstUsed > 0 else {
            return slots
        }
        return slots.compactMap { slot in
            let row = slot.coord.row - firstUsed
            guard row >= 0 else { return nil }
            let coord = GridCoord(row: row, col: slot.coord.col)
            switch slot {
            case .empty:
                return .empty(coord)
            case .hidden(let item, _):
                return .hidden(item, coord)
            case .comingSoon(let item, _):
                return .comingSoon(item, coord)
            case .item(let item, _):
                return .item(item, coord)
            }
        }
    }
}

/// One cell in the fixed board grid. Empty cells keep their position so buttons never slide.
enum BoardSlot: Identifiable, Hashable {
    case empty(GridCoord)
    /// A hidden item still owns this coordinate so Unhide returns to the same cell.
    case hidden(BoardItem, GridCoord)
    /// Dimmed on the child's board, and not tappable, so the seats stay put.
    case comingSoon(BoardItem, GridCoord)
    case item(BoardItem, GridCoord)

    var id: String {
        switch self {
        case .empty(let coord):
            return "empty-\(coord.row)-\(coord.col)"
        case .hidden(let item, _):
            return "hidden-\(item.id)"
        case .comingSoon(let item, _):
            return "coming-\(item.id)"
        case .item(let item, _):
            return item.id
        }
    }

    var coord: GridCoord {
        switch self {
        case .empty(let coord), .hidden(_, let coord), .comingSoon(_, let coord), .item(_, let coord):
            return coord
        }
    }

    var item: BoardItem? {
        switch self {
        case .empty:
            return nil
        case .hidden(let item, _), .comingSoon(let item, _), .item(let item, _):
            return item
        }
    }

    var isEmpty: Bool {
        if case .empty = self { return true }
        return false
    }

    var isHidden: Bool {
        if case .hidden = self { return true }
        return false
    }

    var isComingSoon: Bool {
        if case .comingSoon = self { return true }
        return false
    }

    /// Same occupant, moved to a new seat (used when an alphabet board is reflowed).
    func placed(at coord: GridCoord) -> BoardSlot {
        switch self {
        case .empty:
            return .empty(coord)
        case .hidden(let item, _):
            return .hidden(item, coord)
        case .comingSoon(let item, _):
            return .comingSoon(item, coord)
        case .item(let item, _):
            return .item(item, coord)
        }
    }
}

/// Per-button colors and an optional show-picture/show-word override. Stored on device as an overlay; not copied from any commercial AAC set.
struct CellStyle: Hashable, Codable, Sendable {
    var backgroundHex: String
    var borderHex: String
    /// Nil means follow Settings › Show on buttons.
    var contentMode: ButtonContentMode? = nil

    static let `default` = CellStyle(backgroundHex: "FCFCF7", borderHex: "1C1A17")

    enum CodingKeys: String, CodingKey {
        case backgroundHex, borderHex, contentMode
    }

    init(backgroundHex: String, borderHex: String, contentMode: ButtonContentMode? = nil) {
        self.backgroundHex = backgroundHex
        self.borderHex = borderHex
        self.contentMode = contentMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        backgroundHex = try container.decode(String.self, forKey: .backgroundHex)
        borderHex = try container.decode(String.self, forKey: .borderHex)
        contentMode = try container.decodeIfPresent(ButtonContentMode.self, forKey: .contentMode)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(backgroundHex, forKey: .backgroundHex)
        try container.encode(borderHex, forKey: .borderHex)
        try container.encodeIfPresent(contentMode, forKey: .contentMode)
    }
}

enum ButtonKind: String, Codable, CaseIterable, Sendable {
    case word
    case folder
}
