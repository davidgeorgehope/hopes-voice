package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardSlot
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.data.dropEmptyTopRows
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

/** Imported boards drop fully empty rows at the top for display only (#213). */
class EmptyTopRowsTest {
    private fun grid(rows: Int, cols: Int, filled: Set<Pair<Int, Int>>, hidden: Set<Pair<Int, Int>> = emptySet()): List<BoardSlot> =
        (0 until rows).flatMap { row ->
            (0 until cols).map { col ->
                val key = row to col
                when {
                    key in hidden -> BoardSlot(row, col, item = null, hidden = true)
                    key in filled -> BoardSlot(row, col, item = BoardItem.Word(WordCard(word = "r${row}c$col", slug = "r${row}c$col", imageUrl = "", audioUrl = null)))
                    else -> BoardSlot(row, col, item = null)
                }
            }
        }

    private fun placed(slots: List<BoardSlot>) = slots.filter { it.item != null }.map { it.row to it.col }

    @Test
    fun dropsOnlyEmptyRowsAtTheTop() {
        // "I want" pattern: 4x6 with buttons only in rows 2 and 3.
        val slots = grid(4, 6, setOf(2 to 0, 2 to 5, 3 to 1))
        val out = dropEmptyTopRows(slots)
        assertEquals(2, out.maxOf { it.row } + 1)
        assertEquals(listOf(0 to 0, 0 to 5, 1 to 1), placed(out))
        assertEquals(12, out.size)
    }

    @Test
    fun keepsBoardsThatStartAtTheTopAndEmptyRowsInside() {
        val slots = grid(5, 3, setOf(0 to 1, 2 to 0, 4 to 2))
        assertSame(slots, dropEmptyTopRows(slots))
        // Empty row 1 sits between used rows, so it stays after the top row is dropped.
        val out = dropEmptyTopRows(grid(3, 2, setOf(1 to 0, 2 to 1)))
        assertEquals(4, out.size)
        assertNull(out.first { it.row == 0 && it.col == 1 }.item)
        assertEquals("r2c1", out.first { it.row == 1 && it.col == 1 }.item?.slug)
    }

    @Test
    fun hiddenButtonsDoNotHoldAnEmptyTopRow() {
        val out = dropEmptyTopRows(grid(3, 2, setOf(2 to 0), hidden = setOf(0 to 1)))
        assertEquals(listOf(0 to 0), placed(out))
        assertEquals(2, out.size)
    }

    @Test
    fun emptyBoardIsUnchanged() {
        val slots = grid(2, 2, emptySet())
        assertSame(slots, dropEmptyTopRows(slots))
    }
}
