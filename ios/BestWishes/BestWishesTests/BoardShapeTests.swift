import SwiftUI
import XCTest
@testable import BestWishes

final class BoardShapeTests: XCTestCase {
    private func height(available: CGFloat, rows: Int, width: CGFloat) -> CGFloat {
        BoardChrome.shapedCellHeight(available: available, rows: rows, cellWidth: width, verticalPadding: 14, spacing: 22, minimum: 80)
    }

    func testRoomyScreenFitsTheRowsSetting() {
        // 4 rows in 800 pt: (800 - 28 - 66) / 4 = 176, taller than wide (162).
        XCTAssertEqual(height(available: 800, rows: 4, width: 162), 176)
        XCTAssertGreaterThanOrEqual(176 / 162, BoardChrome.minimumCellAspect)
    }

    func testTooManyRowsShowFewerWholeRowsInstead() {
        // 6 rows in 640 pt would be 83 pt, shorter than the 162 pt width. 3 square rows fit.
        let h = height(available: 640, rows: 6, width: 162)
        XCTAssertEqual(h, 189)
        XCTAssertGreaterThanOrEqual(h / 162, BoardChrome.minimumCellAspect)
    }

    func testLandscapeKeepsButtonsFromGoingFlat() {
        // Wide cells, short board: 6 rows would be short strips. Show 2 rows, at least as tall as wide.
        let h = height(available: 600, rows: 6, width: 255)
        XCTAssertEqual(h, 275)
        XCTAssertGreaterThanOrEqual(h / 255, BoardChrome.minimumCellAspect)
    }

    func testTinyBoardStillGivesOneUsableRow() {
        // Not enough height for even one square cell: still don't go shorter than wide.
        XCTAssertEqual(height(available: 120, rows: 6, width: 255), 255)
    }

    func testBoardCellsStaySquareOrPortraitOnEveryPhoneAndPad() {
        // iPhone SE, 16 Pro, 16 Pro Max, iPad mini portrait, iPad mini landscape.
        let screens: [(CGFloat, CGFloat, UserInterfaceSizeClass)] = [
            (375, 667, .compact),
            (393, 852, .compact),
            (430, 932, .compact),
            (744, 1133, .regular),
            (1133, 744, .regular),
        ]
        for (width, height, size) in screens {
            for columns in 2...8 {
                let chrome = BoardChrome.make(horizontalSizeClass: size, availableWidth: width, columnCount: columns, availableHeight: height)
                XCTAssertGreaterThanOrEqual(chrome.coreRowHeight, chrome.coreCellWidth - 0.5, "core row at \(width)×\(height) \(columns) col")
                let pictureShare = chrome.coreImageHeight / max(chrome.coreRowHeight, 1)
                XCTAssertGreaterThanOrEqual(pictureShare, 0.74, "core picture share \(pictureShare) at \(width)")
                XCTAssertLessThanOrEqual(pictureShare, 0.90, "core picture share \(pictureShare) at \(width)")
                // Board area after a typical title, message bar, and core row.
                let available = max(height - 260, 200)
                for rows in 2...8 {
                    let cellH = chrome.boardCellHeight(
                        available: available,
                        rows: rows,
                        cellWidth: chrome.cellWidth,
                        verticalPadding: chrome.gridPadding + chrome.highlightStroke,
                        spacing: chrome.gridSpacing
                    )
                    XCTAssertGreaterThanOrEqual(cellH + 0.5, chrome.cellWidth * BoardChrome.tightRowAspect, "\(columns)×\(rows) at \(width)×\(height): \(cellH) < \(chrome.cellWidth)")
                    XCTAssertLessThanOrEqual(cellH, chrome.cellWidth * BoardChrome.maximumCellAspect + 0.5)
                    XCTAssertLessThanOrEqual(chrome.cellWidth, chrome.maxCellSide)
                }
            }
        }
    }

    func testAPlainFillUsesAWhiteCardAndAnInkRim() {
        XCTAssertTrue(PecsCard.isPlainFill("FCFCF7"))
        XCTAssertTrue(PecsCard.isPlainFill("FFFFFF"))
        XCTAssertFalse(PecsCard.isPlainFill("93C47D"))
        XCTAssertEqual(PecsCard.paper(nil, hex: "FCFCF7"), Color.white)
    }

    func testAPageFillsTheBoardWithoutPeekingTheNextRow() {
        // iPhone SE, 16 Pro, 16 Pro Max, iPad mini portrait and landscape.
        let screens: [(CGFloat, CGFloat, UserInterfaceSizeClass)] = [
            (375, 667, .compact),
            (393, 852, .compact),
            (430, 932, .compact),
            (744, 1133, .regular),
            (1133, 744, .regular),
        ]
        for (width, height, size) in screens {
            for columns in 2...6 {
                let chrome = BoardChrome.make(horizontalSizeClass: size, availableWidth: width, columnCount: columns, availableHeight: height)
                let available = max(height - 260, 200)
                let pad = chrome.gridPadding + chrome.highlightStroke
                for occupied in 3...10 {
                    let cellH = chrome.boardCellHeight(
                        available: available,
                        rows: occupied,
                        cellWidth: chrome.cellWidth,
                        verticalPadding: pad,
                        spacing: chrome.gridSpacing
                    )
                    let visible = chrome.rowsThatFit(
                        available: available,
                        cellHeight: cellH,
                        verticalPadding: pad,
                        spacing: chrome.gridSpacing
                    )
                    let page = chrome.boardPageHeight(rows: visible, cellHeight: cellH, verticalPadding: pad)
                    XCTAssertLessThanOrEqual(page, available + 0.5, "\(columns) col, \(occupied) occupied at \(width)×\(height): page \(page) taller than \(available)")
                    // Next row must start on or below the fold so a row that begins
                    // on screen also ends on screen.
                    if occupied > visible, page + 0.5 < available {
                        // Can't fill further without turning the card into a poster; the
                        // board pages at the board height so this leftover does not peek.
                        let cap = chrome.cellWidth * BoardChrome.maximumCellAspect
                        XCTAssertEqual(cellH, cap, accuracy: 0.5, "\(columns) col, \(occupied) occupied at \(width)×\(height): leftover \(available - page) under a cell shorter than the cap")
                    }
                }
            }
        }
    }
}
