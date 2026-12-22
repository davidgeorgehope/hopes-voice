package com.davidgeorgehope.hopesvoice.data

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Phone (compact width) board tile layout: the numbers and rules of iOS BoardChrome for a compact screen (#181), kept as
 * plain functions so tests/shared/cases/phone-tiles.json can check them on both apps. All lengths are dp (iOS points).
 */
object TileLayout {
    const val GRID_PADDING = 10.0
    const val GRID_SPACING = 8.0
    const val HIGHLIGHT_STROKE = 5.0
    const val MIN_CELL_HEIGHT = 64.0
    const val MIN_LANDSCAPE_CELL_HEIGHT_COMPACT = 54.0
    const val MIN_LANDSCAPE_CELL_HEIGHT_REGULAR = 68.0
    const val MAX_CELL_SIDE = 200.0
    const val MIN_ASPECT = 1.0
    const val MIN_LANDSCAPE_ASPECT = 0.35
    const val MAX_ASPECT = 1.6
    const val TITLE_SIZE = 15.0
    const val LABEL_LINES = 2
    const val LABEL_MIN_SCALE = 0.45
    const val LABEL_VERTICAL_PADDING = 3.0
    const val LABEL_HORIZONTAL_PADDING = 5.0

    /** Phone layout applies below this width; the same cut iOS uses with its size class. */
    const val COMPACT_BELOW = 600.0

    /** Width of one cell when [columns] cells share a screen [width] wide (margins and gaps included). */
    fun cellWidth(width: Double, columns: Int): Double {
        val cols = max(columns, 1)
        val inner = width - GRID_PADDING * 2 - GRID_SPACING * (cols - 1)
        return min(max(floor(inner / cols), 1.0), MAX_CELL_SIDE)
    }

    /** Whole rows of [cellHeight] that fit in [available], with padding and gaps. */
    fun rowsThatFit(available: Double, cellHeight: Double, verticalPadding: Double, spacing: Double): Int {
        val inner = available - verticalPadding * 2
        val row = cellHeight + spacing
        if (row <= 0 || inner <= 0) return 1
        return max(floor((inner + spacing) / row + 0.0001).toInt(), 1)
    }

    /**
     * Cell height: square at least (never under [MIN_CELL_HEIGHT]); show as many whole rows as fit, then stretch them so
     * the board fills [available] and the next row starts at the fold, up to [MAX_ASPECT] times the width.
     */
    fun cellHeight(available: Double, rows: Int, cellWidth: Double): Double {
        val width = min(max(cellWidth, 1.0), MAX_CELL_SIDE)
        val verticalPadding = GRID_PADDING + HIGHLIGHT_STROKE
        val square = max(MIN_CELL_HEIGHT, width * MIN_ASPECT)
        val cap = width * MAX_ASPECT
        val visible = max(min(max(rows, 1), rowsThatFit(available, square, verticalPadding, GRID_SPACING)), 1)
        val inner = available - verticalPadding * 2 - GRID_SPACING * max(visible - 1, 0)
        return min(max(inner / visible, square), cap)
    }

    /**
     * Landscape imported-board cell height (#213): allows cells to go wider than tall down to the
     * landscape height/aspect floor so all viewport rows fit on wide and foldable screens.
     */
    fun landscapeImportedCellHeight(
        available: Double,
        rows: Int,
        cellWidth: Double,
        verticalPadding: Double,
        spacing: Double,
        compact: Boolean,
    ): Double {
        val maxSide = if (compact) MAX_CELL_SIDE else 280.0
        val width = min(max(cellWidth, 1.0), maxSide)
        val minHeight = if (compact) MIN_LANDSCAPE_CELL_HEIGHT_COMPACT else MIN_LANDSCAPE_CELL_HEIGHT_REGULAR
        val floorHeight = max(minHeight, width * MIN_LANDSCAPE_ASPECT)
        val cap = width * MAX_ASPECT
        val visible = max(min(max(rows, 1), rowsThatFit(available, floorHeight, verticalPadding, spacing)), 1)
        val inner = available - verticalPadding * 2 - spacing * max(visible - 1, 0)
        return min(max(inner / visible, floorHeight), cap)
    }

    /**
     * How far to shrink a word's text so its longest unbreakable piece (words break at spaces, hyphens and slashes) fits
     * a cell [cellWidth] wide: 1.0 when it fits, never below [LABEL_MIN_SCALE]. Compose cannot shrink text to fit, so
     * this estimates the width of heavy text (about 0.64 of the size per letter).
     */
    fun labelScale(text: String, cellWidth: Double, size: Double): Double {
        val longest = text.split(' ', '-', '/').maxOfOrNull { it.length } ?: 0
        if (longest == 0) return 1.0
        val room = cellWidth - LABEL_HORIZONTAL_PADDING * 2
        return min(1.0, max(LABEL_MIN_SCALE, room / (longest * 0.64 * size)))
    }
}
