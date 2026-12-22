import SwiftUI
import XCTest
@testable import BestWishes

final class BoardChromeTests: XCTestCase {
    /// iPhone 16 Pro logical portrait width.
    private let iPhoneWidth: CGFloat = 393
    /// 11-inch iPad logical portrait width (approx).
    private let iPadWidth: CGFloat = 820

    func testFourColumnsFitIPhone16ProWidth() {
        let chrome = BoardChrome.make(
            horizontalSizeClass: .compact,
            availableWidth: iPhoneWidth,
            columnCount: 4
        )
        XCTAssertTrue(chrome.isCompact)
        XCTAssertLessThanOrEqual(chrome.boardRowWidth, iPhoneWidth)
        XCTAssertGreaterThan(chrome.cellWidth, 40)
    }

    func testThreeColumnsFitIPhoneAndIPadWidth() {
        let phone = BoardChrome.make(
            horizontalSizeClass: .compact,
            availableWidth: iPhoneWidth,
            columnCount: 3
        )
        XCTAssertLessThanOrEqual(phone.boardRowWidth, iPhoneWidth)

        let pad = BoardChrome.make(
            horizontalSizeClass: .regular,
            availableWidth: iPadWidth,
            columnCount: 4
        )
        XCTAssertFalse(pad.isCompact)
        XCTAssertLessThanOrEqual(pad.boardRowWidth, iPadWidth)
    }

    func testSentenceStripFitsIPhone16ProWidth() {
        let chrome = BoardChrome.make(
            horizontalSizeClass: .compact,
            availableWidth: iPhoneWidth,
            columnCount: 3
        )
        XCTAssertLessThanOrEqual(chrome.sentenceStripWidth, iPhoneWidth)
        XCTAssertGreaterThanOrEqual(chrome.minimumChipWellWidth, 140)
        XCTAssertGreaterThan(chrome.chipWidth, 0)
        XCTAssertLessThan(chrome.chipWidth, chrome.minimumChipWellWidth)
    }

    func testCoreRowSixCellsFitIPhone16ProWidth() {
        let chrome = BoardChrome.make(
            horizontalSizeClass: .compact,
            availableWidth: iPhoneWidth,
            columnCount: 3
        )
        XCTAssertLessThanOrEqual(chrome.coreRowWidth, iPhoneWidth)
        XCTAssertGreaterThan(chrome.coreCellWidth, 30)
        XCTAssertEqual(chrome.coreRowHeight, chrome.coreImageHeight + chrome.coreLabelHeight)
    }

    func testSentenceStripFitsIPadWidth() {
        let chrome = BoardChrome.make(
            horizontalSizeClass: .regular,
            availableWidth: iPadWidth,
            columnCount: 4
        )
        XCTAssertLessThanOrEqual(chrome.sentenceStripWidth, iPadWidth)
        XCTAssertLessThanOrEqual(chrome.coreRowWidth, iPadWidth)
    }

    /// iPhone SE, 16 Pro, and Pro Max portrait widths plus an iPad mini: rows fit the width.
    func testEveryRowFitsCommonPhoneAndPadWidths() {
        for width: CGFloat in [375, 393, 440, 744] {
            for columns in 2...8 {
                let chrome = BoardChrome.make(horizontalSizeClass: width < 600 ? .compact : .regular, availableWidth: width, columnCount: columns)
                XCTAssertLessThanOrEqual(chrome.boardRowWidth, width, "\(columns) columns at \(width)")
                XCTAssertLessThanOrEqual(chrome.coreRowWidth, width, "core row at \(width)")
                XCTAssertLessThanOrEqual(chrome.sentenceStripWidth, width, "message bar at \(width)")
            }
        }
    }

    func testFittedCellHeightSharesTheHeightAndHasAFloor() {
        // 4 rows in 500 pt with 15 pt padding top and bottom and 8 pt gaps.
        let h = BoardChrome.fittedCellHeight(available: 500, rows: 4, verticalPadding: 15, spacing: 8, minimum: 64)
        XCTAssertEqual(h, 111)
        XCTAssertLessThanOrEqual(h * 4 + 8 * 3 + 30, 500)
        // A short landscape phone board floors at the minimum and scrolls instead.
        XCTAssertEqual(BoardChrome.fittedCellHeight(available: 150, rows: 4, verticalPadding: 15, spacing: 8, minimum: 72), 72)
        XCTAssertEqual(BoardChrome.fittedCellHeight(available: 500, rows: 0, verticalPadding: 15, spacing: 8, minimum: 72), 470)
    }

    func testIPadMiniLandscapeKeepsCoreRowCompactSoTheGridOwnsTheScreen() {
        // iPad mini landscape logical size. If a caregiver turns core words or
        // recents on, they stay a compact toolbar, never a second full-width
        // board that would crush the grid. Message bar sizing is unchanged.
        let chrome = BoardChrome.make(
            horizontalSizeClass: .regular,
            availableWidth: 1133,
            columnCount: 6,
            availableHeight: 744
        )
        XCTAssertFalse(chrome.isCompact)
        XCTAssertEqual(chrome.stripHeight, 84)
        XCTAssertLessThanOrEqual(chrome.coreRowHeight, 96)
        XCTAssertLessThanOrEqual(chrome.coreCellWidth, 80)
        let sticky = (chrome.coreRowHeight + 16) * 2
        XCTAssertLessThan(sticky, 744 * 0.30, "core + recents must not take a third of a short iPad")
        let board = 744 - 64 - chrome.stripHeight
        XCTAssertGreaterThan(board, 744 * 0.70, "the grid should keep most of the height when sticky rows are off")
    }

    func testIPadPortraitAlsoKeepsCoreRowCompact() {
        let chrome = BoardChrome.make(
            horizontalSizeClass: .regular,
            availableWidth: 744,
            columnCount: 4,
            availableHeight: 1133
        )
        XCTAssertEqual(chrome.stripHeight, 116)
        XCTAssertLessThanOrEqual(chrome.coreRowHeight, 96)
    }

    func testPhoneCoreRowStillFitsAndStaysUsable() {
        let chrome = BoardChrome.make(
            horizontalSizeClass: .compact,
            availableWidth: 393,
            columnCount: 3,
            availableHeight: 852
        )
        XCTAssertTrue(chrome.isCompact)
        XCTAssertLessThanOrEqual(chrome.coreRowWidth, 393)
        XCTAssertGreaterThan(chrome.coreCellWidth, 30)
        XCTAssertGreaterThanOrEqual(chrome.coreRowHeight, 72)
    }
    /// tests/shared/cases/phone-tiles.json: the phone tile rules Android matches (#181).
    func testSharedPhoneTileCases() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/phone-tiles.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let compact = shared["compact"] as! [String: Double]
        let phone = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 393, columnCount: 3)
        XCTAssertEqual(phone.gridPadding, compact["gridPadding"])
        XCTAssertEqual(phone.gridSpacing, compact["gridSpacing"])
        XCTAssertEqual(phone.highlightStroke, compact["highlightStroke"])
        XCTAssertEqual(phone.minimumCellHeight, compact["minimumCellHeight"])
        XCTAssertEqual(phone.maxCellSide, compact["maxCellSide"])
        XCTAssertEqual(phone.cellTitleSize, compact["cellTitleSize"])
        XCTAssertEqual(phone.cellLabelMinHeight, compact["cellLabelMinHeight"])
        let aspect = shared["aspect"] as! [String: Double]
        XCTAssertEqual(BoardChrome.minimumCellAspect, aspect["min"])
        XCTAssertEqual(BoardChrome.maximumCellAspect, aspect["max"])
        let label = shared["label"] as! [String: Any]
        XCTAssertEqual(PecsCardLabelLayout.lineLimit, label["lineLimit"] as? Int)
        XCTAssertEqual(PecsCardLabelLayout.minimumScale, label["minimumScale"] as? CGFloat)

        let widths = shared["cellWidth"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(widths.count, 10)
        for c in widths {
            let id = c["id"] as! String
            let chrome = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: c["width"] as! CGFloat, columnCount: c["columns"] as! Int)
            XCTAssertEqual(chrome.cellWidth, c["expect"] as! CGFloat, accuracy: 1e-9, id)
        }
        let heights = shared["cellHeight"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(heights.count, 6)
        let chrome = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 393, columnCount: 3)
        let verticalPadding = chrome.gridPadding + chrome.highlightStroke
        for c in heights {
            let id = c["id"] as! String
            let available = c["available"] as! CGFloat
            let h = chrome.boardCellHeight(
                available: available,
                rows: c["rows"] as! Int,
                cellWidth: c["cellWidth"] as! CGFloat,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing
            )
            XCTAssertEqual(h, c["expect"] as! CGFloat, accuracy: 1e-9, id)
            XCTAssertEqual(chrome.rowsThatFit(available: available, cellHeight: h, verticalPadding: verticalPadding, spacing: chrome.gridSpacing), c["rowsThatFit"] as! Int, id)
        }
    }

    /// Landscape imported boards allow wider-than-tall cells so all 4 viewport rows fit
    /// on wide and foldable screens without clipping (#213).
    func testLandscapeImportedBoardFitsAllViewportRows() {
        struct LandscapeCase {
            let name: String
            let sizeClass: UserInterfaceSizeClass
            let width: CGFloat
            let height: CGFloat
            let usableHeight: CGFloat
            let cols: Int
            let rows: Int
            let expectedVisible: Int
        }
        let cases: [LandscapeCase] = [
            .init(name: "folded-landscape", sizeClass: .compact, width: 678, height: 466, usableHeight: 313,
                  cols: 6, rows: 4, expectedVisible: 4),
            .init(name: "unfolded-landscape", sizeClass: .regular, width: 951, height: 669, usableHeight: 519,
                  cols: 6, rows: 4, expectedVisible: 4),
            .init(name: "unfolded-with-core", sizeClass: .regular, width: 951, height: 669, usableHeight: 420,
                  cols: 6, rows: 4, expectedVisible: 4),
            .init(name: "ipad-mini-landscape", sizeClass: .regular, width: 1133, height: 744, usableHeight: 580,
                  cols: 6, rows: 4, expectedVisible: 4),
            .init(name: "ipad-11-landscape", sizeClass: .regular, width: 1194, height: 834, usableHeight: 660,
                  cols: 6, rows: 4, expectedVisible: 4),
            .init(name: "phone-max-landscape", sizeClass: .compact, width: 956, height: 440, usableHeight: 295,
                  cols: 6, rows: 4, expectedVisible: 4)
        ]
        for item in cases {
            let chrome = BoardChrome.make(
                horizontalSizeClass: item.sizeClass,
                availableWidth: item.width,
                columnCount: item.cols,
                availableHeight: item.height
            )
            let verticalPadding = chrome.gridPadding + chrome.highlightStroke
            let cellWidth = chrome.cellWidth(columns: item.cols)
            let cellHeight = chrome.boardCellHeight(
                available: item.usableHeight,
                rows: item.rows,
                cellWidth: cellWidth,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing,
                allowWideCells: true
            )
            let fit = chrome.rowsThatFit(
                available: item.usableHeight,
                cellHeight: cellHeight,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing
            )
            XCTAssertEqual(fit, item.expectedVisible, "\(item.name): got \(fit) rows (h=\(cellHeight))")
            XCTAssertGreaterThanOrEqual(cellHeight, chrome.minimumLandscapeCellHeight, item.name)
            let used = cellHeight * CGFloat(fit) + chrome.gridSpacing * CGFloat(fit - 1) + verticalPadding * 2
            XCTAssertLessThanOrEqual(used, item.usableHeight + 0.5, "\(item.name): overflows height")
        }
    }
}
