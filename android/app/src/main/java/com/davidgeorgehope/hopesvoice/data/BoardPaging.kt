package com.davidgeorgehope.hopesvoice.data

/** How a tall board moves between screens of buttons. */
data class BoardPaging(
    /** Show Previous / Next and "page 2 of 3". Off by default. */
    val showButtons: Boolean = false,
    /** A swipe or Next moves one whole page, so a row is never cut off. On by default. */
    val scrollByPage: Boolean = true,
) {
    companion object {
        val DEFAULT = BoardPaging()

        fun pageCount(totalRows: Int, rowsPerPage: Int): Int {
            val rows = maxOf(totalRows, 1)
            val perPage = maxOf(rowsPerPage, 1)
            return maxOf((rows + perPage - 1) / perPage, 1)
        }

        fun clamp(page: Int, count: Int): Int {
            val total = maxOf(count, 1)
            return minOf(maxOf(page, 0), total - 1)
        }

        fun label(page: Int, count: Int): String {
            val shown = clamp(page, count) + 1
            return "page $shown of ${maxOf(count, 1)}"
        }

        fun <T> slicePacked(items: List<T>, columns: Int, rowsPerPage: Int, page: Int): List<T> {
            val cols = maxOf(columns, 1)
            val per = maxOf(rowsPerPage, 1)
            val totalRows = if (items.isEmpty()) 1 else (items.size + cols - 1) / cols
            val count = pageCount(totalRows, per)
            val index = clamp(page, count)
            val start = index * per * cols
            if (start >= items.size) return emptyList()
            val end = minOf(items.size, start + per * cols)
            return items.subList(start, end)
        }

        fun sliceSlots(slots: List<BoardSlot>, rowsPerPage: Int, page: Int): List<BoardSlot> {
            if (slots.isEmpty()) return emptyList()
            val per = maxOf(rowsPerPage, 1)
            val totalRows = slots.maxOf { it.row } + 1
            val count = pageCount(totalRows, per)
            val index = clamp(page, count)
            val startRow = index * per
            val endRow = startRow + per
            return slots.filter { it.row in startRow until endRow }
        }
    }
}

/** Caregiver-chosen grid size. Home core words stay six columns for motor memory. */
/** One folder's own size on the default board (#163). */
data class FolderGridSize(val columns: Int, val rows: Int)

object GridSize {
    val COLUMN_RANGE = 2..8
    val ROW_RANGE = 2..8
    const val DEFAULT_COLUMNS = 3
    const val DEFAULT_ROWS = 4
    const val DEFAULT_PHONE_COLUMNS = 3
    const val DEFAULT_PHONE_ROWS = 4
    const val DEFAULT_PAD_COLUMNS = 4
    const val DEFAULT_PAD_ROWS = 6
    val PRESETS = listOf(2, 3, 4)

    fun clampedColumns(raw: Int): Int = if (raw in COLUMN_RANGE) raw else DEFAULT_COLUMNS

    fun clampedRows(raw: Int): Int = if (raw in ROW_RANGE) raw else DEFAULT_ROWS

    fun resolveColumns(saved: Int, wide: Boolean): Int =
        if (saved in COLUMN_RANGE) saved else if (wide) DEFAULT_PAD_COLUMNS else DEFAULT_PHONE_COLUMNS

    fun resolveRows(saved: Int, wide: Boolean): Int =
        if (saved in ROW_RANGE) saved else if (wide) DEFAULT_PAD_ROWS else DEFAULT_PHONE_ROWS
}
