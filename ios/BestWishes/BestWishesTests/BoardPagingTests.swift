import XCTest
@testable import BestWishes

final class BoardPagingTests: XCTestCase {
    func testPageCountRoundsUp() {
        XCTAssertEqual(BoardPaging.pageCount(totalRows: 1, rowsPerPage: 4), 1)
        XCTAssertEqual(BoardPaging.pageCount(totalRows: 4, rowsPerPage: 4), 1)
        XCTAssertEqual(BoardPaging.pageCount(totalRows: 5, rowsPerPage: 4), 2)
        XCTAssertEqual(BoardPaging.pageCount(totalRows: 9, rowsPerPage: 4), 3)
        XCTAssertEqual(BoardPaging.pageCount(totalRows: 0, rowsPerPage: 4), 1)
        XCTAssertEqual(BoardPaging.pageCount(totalRows: 8, rowsPerPage: 0), 8)
    }

    func testClampStaysInsideTheBoard() {
        XCTAssertEqual(BoardPaging.clamp(-1, count: 3), 0)
        XCTAssertEqual(BoardPaging.clamp(0, count: 3), 0)
        XCTAssertEqual(BoardPaging.clamp(2, count: 3), 2)
        XCTAssertEqual(BoardPaging.clamp(9, count: 3), 2)
        XCTAssertEqual(BoardPaging.clamp(1, count: 0), 0)
    }

    func testLabelIsPlainEnglish() {
        XCTAssertEqual(BoardPaging.label(page: 0, count: 3), "page 1 of 3")
        XCTAssertEqual(BoardPaging.label(page: 2, count: 3), "page 3 of 3")
        XCTAssertEqual(BoardPaging.label(page: 9, count: 3), "page 3 of 3")
        XCTAssertEqual(BoardPaging.label(page: 0, count: 1), "page 1 of 1")
    }

    func testDefaultsKeepTodayAndHideButtons() {
        XCTAssertFalse(BoardPaging.default.showButtons)
        XCTAssertTrue(BoardPaging.default.scrollByPage)
        var settings = ProfileSettings.default
        XCTAssertFalse(settings.showsPageButtons)
        XCTAssertTrue(settings.scrollsByPage)
    }
}
