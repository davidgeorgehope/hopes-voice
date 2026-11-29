import Foundation

/// How a tall board moves between screens of buttons.
struct BoardPaging: Equatable, Sendable {
    /// Show Previous / Next and "page 2 of 3". Off by default.
    var showButtons: Bool
    /// Swipe moves one whole page, so a row is never cut off. On by default, matching today's board.
    var scrollByPage: Bool

    static let `default` = BoardPaging(showButtons: false, scrollByPage: true)

    static func pageCount(totalRows: Int, rowsPerPage: Int) -> Int {
        let rows = max(totalRows, 1)
        let perPage = max(rowsPerPage, 1)
        return max((rows + perPage - 1) / perPage, 1)
    }

    static func clamp(_ page: Int, count: Int) -> Int {
        let count = max(count, 1)
        return min(max(page, 0), count - 1)
    }

    static func label(page: Int, count: Int) -> String {
        let page = clamp(page, count: count) + 1
        return "page \(page) of \(max(count, 1))"
    }
}
