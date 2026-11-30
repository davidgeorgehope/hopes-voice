package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardPaging
import com.davidgeorgehope.hopesvoice.data.GridSize
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BoardPagingTest {
    @Test
    fun pageCountRoundsUp() {
        assertEquals(1, BoardPaging.pageCount(1, 4))
        assertEquals(1, BoardPaging.pageCount(4, 4))
        assertEquals(2, BoardPaging.pageCount(5, 4))
        assertEquals(3, BoardPaging.pageCount(9, 4))
        assertEquals(1, BoardPaging.pageCount(0, 4))
        assertEquals(8, BoardPaging.pageCount(8, 0))
    }

    @Test
    fun clampStaysInsideTheBoard() {
        assertEquals(0, BoardPaging.clamp(-1, 3))
        assertEquals(0, BoardPaging.clamp(0, 3))
        assertEquals(2, BoardPaging.clamp(2, 3))
        assertEquals(2, BoardPaging.clamp(9, 3))
        assertEquals(0, BoardPaging.clamp(1, 0))
    }

    @Test
    fun labelIsPlainEnglish() {
        assertEquals("page 1 of 3", BoardPaging.label(0, 3))
        assertEquals("page 3 of 3", BoardPaging.label(2, 3))
        assertEquals("page 3 of 3", BoardPaging.label(9, 3))
        assertEquals("page 1 of 1", BoardPaging.label(0, 1))
    }

    @Test
    fun defaultsKeepTodayAndHideButtons() {
        assertFalse(BoardPaging.DEFAULT.showButtons)
        assertTrue(BoardPaging.DEFAULT.scrollByPage)
        assertFalse(ProfilePreferences.DEFAULT.paging.showButtons)
        assertTrue(ProfilePreferences.DEFAULT.paging.scrollByPage)
    }

    @Test
    fun gridSizeClampsToTwoThroughEight() {
        assertEquals(3, GridSize.clampedColumns(1))
        assertEquals(3, GridSize.clampedColumns(9))
        assertEquals(5, GridSize.clampedColumns(5))
        assertEquals(6, GridSize.clampedColumns(6))
        assertEquals(4, GridSize.clampedRows(1))
        assertEquals(8, GridSize.clampedRows(8))
        assertEquals(3, GridSize.resolveColumns(0, wide = false))
        assertEquals(4, GridSize.resolveColumns(0, wide = true))
        assertEquals(6, GridSize.resolveRows(0, wide = true))
        assertEquals(4, GridSize.resolveRows(0, wide = false))
        assertEquals(2, GridSize.resolveColumns(2, wide = true))
    }

    @Test
    fun packedSliceShowsOnePageOfCells() {
        val items = (0 until 15).toList()
        assertEquals(listOf(0, 1, 2, 3, 4, 5, 6, 7), BoardPaging.slicePacked(items, columns = 4, rowsPerPage = 2, page = 0))
        assertEquals(listOf(8, 9, 10, 11, 12, 13, 14), BoardPaging.slicePacked(items, columns = 4, rowsPerPage = 2, page = 1))
        assertEquals(listOf(8, 9, 10, 11, 12, 13, 14), BoardPaging.slicePacked(items, columns = 4, rowsPerPage = 2, page = 9))
    }
}
