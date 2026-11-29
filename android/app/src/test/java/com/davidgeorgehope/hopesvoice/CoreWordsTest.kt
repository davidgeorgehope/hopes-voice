package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.CoreWords
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.WordCard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CoreWordsTest {
    @Test
    fun fixedOrderAndSixColumns() {
        assertEquals(6, CoreWords.COLUMNS_PER_ROW)
        assertEquals(36, CoreWords.WORDS.size)
        assertEquals(
            listOf("I", "you", "want", "more", "go", "stop"),
            CoreWords.WORDS.take(6),
        )
        assertEquals(listOf("what", "where"), CoreWords.WORDS.takeLast(2))
    }

    @Test
    fun homeItemsUseExistingButtonAndThenFolders() {
        val existingWant = WordCard(word = "want", slug = "want", imageUrl = "/assets/want/image.png")
        val food = FolderCard(slug = "food", name = "Food")
        val items = CoreWords.items(
            existing = { label -> if (label.equals("want", ignoreCase = true)) existingWant else null },
            folders = listOf(food),
        )
        assertEquals(37, items.size)
        val want = items[2] as BoardItem.Word
        assertEquals("want", want.card.slug)
        assertEquals("/assets/want/image.png", want.card.imageUrl)
        assertFalse(CoreWords.isCoreTile(want.card))

        val i = items[0] as BoardItem.Word
        assertEquals("I", i.card.word)
        assertEquals("core:i", i.card.slug)
        assertTrue(CoreWords.isCoreTile(i.card))

        val last = items.last() as BoardItem.Folder
        assertEquals("food", last.folder.slug)
    }
}
