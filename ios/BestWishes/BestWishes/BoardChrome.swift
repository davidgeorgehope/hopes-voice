import SwiftUI

private struct BoardChromeKey: EnvironmentKey {
    static let defaultValue = BoardChrome.make(
        horizontalSizeClass: .regular,
        availableWidth: 800,
        columnCount: 3
    )
}

extension EnvironmentValues {
    var boardChrome: BoardChrome {
        get { self[BoardChromeKey.self] }
        set { self[BoardChromeKey.self] = newValue }
    }
}

/// Size-class-aware measurements so the board, core row, and sentence bar fit the screen width.
struct BoardChrome: Equatable {
    let isCompact: Bool
    let availableWidth: CGFloat
    let columnCount: Int

    let gridSpacing: CGFloat
    let gridPadding: CGFloat
    let stripSpacing: CGFloat
    let stripPadding: CGFloat
    let stripVerticalPadding: CGFloat
    let stripHeight: CGFloat
    let stripIconSize: CGFloat
    let stripLabelSize: CGFloat
    let stripPlaceholderSize: CGFloat
    let stripChipSpacing: CGFloat
    let speakWidth: CGFloat
    let sideButtonWidth: CGFloat
    let minimumChipWellWidth: CGFloat
    let chipWidth: CGFloat
    let chipImageHeight: CGFloat
    let chipLabelHeight: CGFloat
    let coreSpacing: CGFloat
    let corePadding: CGFloat
    let coreCellWidth: CGFloat
    let coreImageHeight: CGFloat
    let coreLabelHeight: CGFloat
    let coreTitleSize: CGFloat
    let cellTitleSize: CGFloat
    let cellLabelMinHeight: CGFloat
    let highlightStroke: CGFloat

    var cellWidth: CGFloat { cellWidth(columns: columnCount) }

    /// Width of one board cell when `columns` cells share the board width. Cells are given
    /// exactly this width so a wide label or picture can never push the grid off-screen.
    func cellWidth(columns: Int) -> CGFloat {
        let columns = max(columns, 1)
        let inner = availableWidth - gridPadding * 2 - gridSpacing * CGFloat(columns - 1)
        let raw = max((inner / CGFloat(columns)).rounded(.down), 1)
        return min(raw, maxCellSide)
    }

    var coreRowHeight: CGFloat { coreImageHeight + coreLabelHeight }

    /// Shortest a board cell may get before the board scrolls vertically instead.
    var minimumCellHeight: CGFloat { isCompact ? 64 : 80 }

    /// Shortest a cell may get on a landscape imported board so all viewport rows fit
    /// on screen without crushing the picture and label.
    var minimumLandscapeCellHeight: CGFloat { isCompact ? 54 : 68 }

    /// Largest a button may grow when a small board has room to spare. Bigger than this
    /// and a handful of words look lost on a large iPad; smaller and the picture shrinks.
    var maxCellSide: CGFloat { isCompact ? 200 : 280 }

    /// Height of one cell when `rows` rows (plus padding and spacing) share `available`
    /// points, floored at `minimum`.
    static func fittedCellHeight(
        available: CGFloat,
        rows: Int,
        verticalPadding: CGFloat,
        spacing: CGFloat,
        minimum: CGFloat
    ) -> CGFloat {
        let rows = max(rows, 1)
        let inner = available - verticalPadding * 2 - spacing * CGFloat(rows - 1)
        let fitted = (inner / CGFloat(rows)).rounded(.down)
        return max(fitted, minimum)
    }

    /// Buttons stay square or slightly portrait (never landscape): the picture is the hero.
    static let minimumCellAspect: CGFloat = 1.0
    /// Flattest aspect ratio (height / width) allowed on a landscape imported board.
    static let minimumLandscapeCellAspect: CGFloat = 0.35
    /// A small board may grow taller than wide to fill the screen, but not into a poster.
    static let maximumCellAspect: CGFloat = 1.6
    /// Never go shorter than square; leftover space is empty at the bottom of the page.
    static let tightRowAspect: CGFloat = 1.0

    /// Default-board cell height on iPad. Fit `rows` rows to the height, but if that makes
    /// buttons flatter than `minimumCellAspect` (landscape, or many rows), show fewer whole
    /// rows on screen and let the rest scroll. Depends only on the screen and the Rows
    /// setting, never on how many buttons a folder has, so cells keep one size everywhere.
    static func shapedCellHeight(
        available: CGFloat,
        rows: Int,
        cellWidth: CGFloat,
        verticalPadding: CGFloat,
        spacing: CGFloat,
        minimum: CGFloat
    ) -> CGFloat {
        let fitted = fittedCellHeight(available: available, rows: rows, verticalPadding: verticalPadding, spacing: spacing, minimum: minimum)
        let flattest = (cellWidth * minimumCellAspect).rounded(.down)
        guard fitted < flattest else { return fitted }
        let inner = available - verticalPadding * 2
        let rowsThatFit = Int(((inner + spacing) / (flattest + spacing)).rounded(.down))
        guard rowsThatFit >= 1 else { return max(flattest, minimum) }
        let refit = fittedCellHeight(available: available, rows: min(rowsThatFit, max(rows, 1)), verticalPadding: verticalPadding, spacing: spacing, minimum: minimum)
        return max(refit, flattest)
    }

    /// Cell height for a board page: show as many whole rows as fit, then stretch them so
    /// the page fills `available` and the next row starts on the fold (no peek, no leftover sliver).
    /// When `allowWideCells` is true (landscape imported boards), cells may go wider than tall
    /// down to `minimumLandscapeCellHeight` / `minimumLandscapeCellAspect` so all viewport rows fit.
    func boardCellHeight(
        available: CGFloat,
        rows: Int,
        cellWidth: CGFloat,
        verticalPadding: CGFloat,
        spacing: CGFloat,
        allowWideCells: Bool = false
    ) -> CGFloat {
        let width = min(max(cellWidth, 1), maxCellSide)
        let requested = max(rows, 1)
        let floorHeight = allowWideCells
            ? max(minimumLandscapeCellHeight, width * Self.minimumLandscapeCellAspect)
            : max(minimumCellHeight, width * Self.minimumCellAspect)
        let cap = width * Self.maximumCellAspect
        var visible = min(
            requested,
            rowsThatFit(available: available, cellHeight: floorHeight, verticalPadding: verticalPadding, spacing: spacing)
        )
        visible = max(visible, 1)
        let inner = available - verticalPadding * 2 - spacing * CGFloat(max(visible - 1, 0))
        // Exact division so the page meets the fold; rounding down left a sliver
        // that let the next row start on-screen in UI tests.
        let exact = inner / CGFloat(visible)
        return min(max(exact, floorHeight), cap)
    }

    /// How many whole rows of `cellHeight` fit in `available` (with padding and gaps).
    func rowsThatFit(available: CGFloat, cellHeight: CGFloat, verticalPadding: CGFloat, spacing: CGFloat) -> Int {
        let inner = available - verticalPadding * 2
        let row = cellHeight + spacing
        guard row > 0, inner > 0 else { return 1 }
        // A page sized to fill exactly can land at 3.999999999; treat that as 4.
        return max(Int(((inner + spacing) / row + 0.0001).rounded(.down)), 1)
    }

    /// Height of a page that shows `rows` whole cells and no sliver of the next row.
    func boardPageHeight(rows: Int, cellHeight: CGFloat, verticalPadding: CGFloat) -> CGFloat {
        let rows = max(rows, 1)
        return verticalPadding * 2 + cellHeight * CGFloat(rows) + gridSpacing * CGFloat(rows - 1)
    }

    var chipHeight: CGFloat { chipImageHeight + chipLabelHeight }

    var gridItems: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: gridSpacing),
            count: columnCount
        )
    }

    /// Speak + Back + Clear + paddings + a usable chip well must fit `availableWidth`.
    var sentenceStripWidth: CGFloat {
        stripPadding * 2
            + speakWidth
            + sideButtonWidth * 2
            + stripSpacing * 3
            + minimumChipWellWidth
    }

    var coreRowWidth: CGFloat {
        corePadding * 2 + coreSpacing * 5 + coreCellWidth * 6
    }

    var boardRowWidth: CGFloat {
        gridPadding * 2 + gridSpacing * CGFloat(max(columnCount - 1, 0)) + cellWidth * CGFloat(columnCount)
    }

    static func make(
        horizontalSizeClass: UserInterfaceSizeClass?,
        availableWidth: CGFloat,
        columnCount: Int,
        availableHeight: CGFloat = 1_000
    ) -> BoardChrome {
        let width = max(availableWidth, 1)
        let compact = horizontalSizeClass == .compact || width < 600 || availableHeight < 500
        // A short iPad screen (iPad mini in landscape) gets a slimmer message bar and core
        // row so the board keeps most of the height. Widths stay iPad-sized.
        let short = !compact && availableHeight < 900
        let columns = max(columnCount, 1)

        // iPad gaps stay small so pictures get the room (a thin gutter, like a printed board).
        let gridPadding: CGFloat = compact ? 10 : 16
        let gridSpacing: CGFloat = compact ? 8 : 12
        let highlightStroke: CGFloat = compact ? 5 : 6

        let stripPadding: CGFloat = compact ? 10 : 20
        let stripSpacing: CGFloat = compact ? 6 : 14
        let speakWidth: CGFloat = compact ? 64 : 108
        let sideButtonWidth: CGFloat = compact ? 48 : 88
        let stripHeight: CGFloat = compact ? 72 : (short ? 84 : 116)
        let reserved = stripPadding * 2 + speakWidth + sideButtonWidth * 2 + stripSpacing * 3
        let leftover = max(width - reserved, 0)
        let minimumChipWellWidth = max(leftover, compact ? 140 : 180)
        let chipWidth: CGFloat = compact ? 56 : 100
        let chipImageHeight: CGFloat = compact ? 48 : (short ? 46 : 76)
        let chipLabelHeight: CGFloat = compact ? 24 : (short ? 24 : 32)

        let corePadding: CGFloat = compact ? 10 : 20
        let coreSpacing: CGFloat = compact ? 6 : 10
        let coreInner = width - corePadding * 2 - coreSpacing * 5
        let rawCoreWidth = max((coreInner / 6).rounded(.down), 36)
        // Sticky core/recents are a compact toolbar, never a second board of
        // full-width square cards. On a wide iPad that height would eat the grid.
        let maxCoreSide: CGFloat = compact ? rawCoreWidth : 72
        let coreCellWidth = min(rawCoreWidth, maxCoreSide)
        // A slim word under the picture (~20% of the card), the rest for the image.
        // The card is at least as tall as it is wide, like a PECS card.
        let coreLabelHeight: CGFloat = compact ? 18 : 18
        let coreRowMin = max(coreCellWidth, (coreLabelHeight / 0.22).rounded(.up))
        let coreImageHeight = max(coreRowMin - coreLabelHeight, 1)

        return BoardChrome(
            isCompact: compact,
            availableWidth: width,
            columnCount: columns,
            gridSpacing: gridSpacing,
            gridPadding: gridPadding,
            stripSpacing: stripSpacing,
            stripPadding: stripPadding,
            stripVerticalPadding: compact || short ? 8 : 12,
            stripHeight: stripHeight,
            stripIconSize: compact ? 18 : 28,
            stripLabelSize: compact ? 12 : 18,
            stripPlaceholderSize: compact ? 15 : 22,
            stripChipSpacing: compact ? 8 : 12,
            speakWidth: speakWidth,
            sideButtonWidth: sideButtonWidth,
            minimumChipWellWidth: minimumChipWellWidth,
            chipWidth: chipWidth,
            chipImageHeight: chipImageHeight,
            chipLabelHeight: chipLabelHeight,
            coreSpacing: coreSpacing,
            corePadding: corePadding,
            coreCellWidth: coreCellWidth,
            coreImageHeight: coreImageHeight,
            coreLabelHeight: coreLabelHeight,
            coreTitleSize: compact ? 13 : 18,
            cellTitleSize: compact ? 15 : 20,
            cellLabelMinHeight: compact ? 18 : 22,
            highlightStroke: highlightStroke
        )
    }
}
