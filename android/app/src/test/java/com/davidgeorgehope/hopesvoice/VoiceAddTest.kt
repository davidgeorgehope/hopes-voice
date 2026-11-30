package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.CardCreateResult
import com.davidgeorgehope.hopesvoice.data.MemoryCardApi
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.BoardEditor
import com.davidgeorgehope.hopesvoice.data.VoiceAdd
import com.davidgeorgehope.hopesvoice.data.VoiceAddResult
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceAddTest {
    @Test
    fun addPrefixExtractsTheWord() {
        assertEquals("juice", VoiceAdd.word(from = "add juice"))
        assertEquals("bananas", VoiceAdd.word(from = "add bananas"))
        assertEquals("juice", VoiceAdd.word(from = "Add juice"))
        assertEquals("JUICE", VoiceAdd.word(from = "ADD JUICE"))
        assertEquals("juice", VoiceAdd.word(from = "  add   juice  "))
        assertEquals("juice", VoiceAdd.word(from = "add juice."))
    }

    @Test
    fun addWordPrefixWinsOverAdd() {
        assertEquals("juice", VoiceAdd.word(from = "add word juice"))
        assertEquals("juice", VoiceAdd.word(from = "Add word juice"))
        assertEquals("JUICE", VoiceAdd.word(from = "ADD WORD JUICE"))
        assertEquals("juice", VoiceAdd.word(from = "  add  word   juice  "))
        assertNotEquals("word juice", VoiceAdd.word(from = "add word juice"))
        assertEquals("bananas", VoiceAdd.word(from = "add bananas"))
    }

    @Test
    fun newCardForExtractsThePhrase() {
        assertEquals("ice cream", VoiceAdd.word(from = "new card for ice cream"))
        assertEquals("ice cream", VoiceAdd.word(from = "New card for ice cream"))
        assertEquals("X", VoiceAdd.word(from = "new card for X"))
        assertEquals("Apple Pie", VoiceAdd.word(from = "new card for Apple Pie"))
    }

    @Test
    fun bareWordIsTheWord() {
        assertEquals("juice", VoiceAdd.word(from = "juice"))
        assertEquals("bananas", VoiceAdd.word(from = "bananas"))
        assertEquals("ice cream", VoiceAdd.word(from = "ice cream"))
        assertEquals("Daddy", VoiceAdd.word(from = "  Daddy  "))
    }

    @Test
    fun emptyAndWhitespaceDoNotYieldACard() {
        assertNull(VoiceAdd.word(from = ""))
        assertNull(VoiceAdd.word(from = "   "))
        assertNull(VoiceAdd.word(from = "\n\t"))
        assertNull(VoiceAdd.word(from = "add"))
        assertNull(VoiceAdd.word(from = "add "))
        assertNull(VoiceAdd.word(from = "add word"))
        assertNull(VoiceAdd.word(from = "add word "))
        assertNull(VoiceAdd.word(from = "new card for"))
        assertNull(VoiceAdd.word(from = "new card for "))
        assertNull(VoiceAdd.word(from = "..."))
    }

    @Test
    fun parseDoesNotPostAndConfirmPostsTheEditedWord() {
        val api = MemoryCardApi()
        val editor = BoardEditor(MemoryBoardOverlayStore())
        val parsed = VoiceAdd.word(from = "add word juice")
        assertEquals("juice", parsed)
        assertTrue(api.posts.isEmpty())

        val edited = "mango"
        assertNotEquals(edited, parsed)
        val result = VoiceAdd.confirm(edited, folderId = null, cards = api, localAdd = { word, folder -> editor.addWord(word, folder) })
        assertTrue(result is VoiceAddResult.Created)
        val created = result as VoiceAddResult.Created
        assertTrue(created.posted)
        assertEquals(1, api.posts.size)
        assertEquals("mango", api.posts[0].word)
        assertNull(api.posts[0].folderId)
        assertEquals("mango", created.card.word)
    }

    @Test
    fun confirmFallsBackToALocalButtonWhenOffline() {
        val api = MemoryCardApi().apply { reachable = false }
        val editor = BoardEditor(MemoryBoardOverlayStore())
        val result = VoiceAdd.confirm("juice", folderId = "food", cards = api, localAdd = { word, folder -> editor.addWord(word, folder) })
        val created = result as VoiceAddResult.Created
        assertFalse(created.posted)
        assertTrue(created.localFallback)
        assertEquals("juice", created.card.word)
        assertTrue(api.posts.isEmpty())
        assertEquals("juice", editor.current().addedWords.single().word)
        assertEquals("food", editor.current().addedWords.single().folderId)
    }

    @Test
    fun confirmWithoutAnApiAddsLocallyAndNeverPosts() {
        val api = MemoryCardApi()
        val editor = BoardEditor(MemoryBoardOverlayStore())
        val result = VoiceAdd.confirm("cookie", folderId = null, cards = null, localAdd = { word, folder -> editor.addWord(word, folder) })
        val created = result as VoiceAddResult.Created
        assertFalse(created.posted)
        assertTrue(api.posts.isEmpty())
        assertEquals("cookie", editor.current().addedWords.single().word)
    }
}
