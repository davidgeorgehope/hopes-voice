package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.CellStyle
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Select several buttons and hide, show or recolor them at once, with undo (#168). Mirrors iOS BoardMultiEditTests. */
class MultiEditTest {
    private suspend fun session() = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker()).also { it.loadHome() }
    private fun BoardSession.words() = state.items.filterIsInstance<BoardItem.Word>().map { it.slug }

    @Test
    fun selectAllThenToggleOne() = runTest {
        val s = session()
        s.setSelecting(true)
        s.selectAll()
        assertEquals(s.state.items.map { it.slug }.toSet(), s.state.selected)
        val first = s.state.items.first().slug
        s.toggleSelected(first)
        assertFalse(first in s.state.selected)
        s.setSelecting(false)
        assertTrue(s.state.selected.isEmpty())
    }

    @Test
    fun hideShowAndUndo() = runTest {
        val s = session()
        val (a, b) = s.words().take(2)
        s.hideItems(listOf(a, b))
        assertFalse(a in s.words())
        assertFalse(b in s.words())
        assertTrue(s.state.canUndoMultiEdit)
        s.undoMultiEdit()
        assertTrue(a in s.words())
        assertTrue(b in s.words())
        assertFalse(s.state.canUndoMultiEdit)

        s.hideItems(listOf(a))
        s.setEditing(true)
        s.reloadVisibleBoard()
        assertTrue("hidden buttons stay in Edit, dimmed", a in s.words() && a in s.state.hiddenIds)
        s.showItems(listOf(a))
        s.setEditing(false)
        s.reloadVisibleBoard()
        assertTrue(a in s.words())
    }

    @Test
    fun recolorKeepsBorderAndUndoRestores() = runTest {
        val s = session()
        val (a, b) = s.words().take(2)
        s.setButtonColor(a, "FFD966")
        val border = s.state.styles[a]!!.borderHex
        s.recolorItems(listOf(a, b), "6FA8DC")
        assertEquals(CellStyle("6FA8DC", border), s.state.styles[a])
        assertEquals("6FA8DC", s.state.styles[b]?.backgroundHex)
        s.undoMultiEdit()
        assertEquals("FFD966", s.state.styles[a]?.backgroundHex)
        assertNotEquals("6FA8DC", s.state.styles[b]?.backgroundHex)
    }
}
