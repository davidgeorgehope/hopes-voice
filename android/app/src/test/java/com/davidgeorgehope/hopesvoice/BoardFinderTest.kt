package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardFinder
import com.davidgeorgehope.hopesvoice.data.SearchGuideStep
import com.davidgeorgehope.hopesvoice.data.SearchHit
import com.davidgeorgehope.hopesvoice.data.SearchableFolder
import com.davidgeorgehope.hopesvoice.data.SearchableWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BoardFinderTest {
    private val folders = listOf(
        SearchableFolder(id = "food", name = "Food", parentId = null),
        SearchableFolder(id = "snacks", name = "Snacks", parentId = "food"),
    )
    private val words = listOf(
        SearchableWord(slug = "water", word = "water", folderId = "food"),
        SearchableWord(slug = "apple", word = "apple", folderId = "snacks"),
        SearchableWord(slug = "help", word = "help", folderId = null),
    )

    @Test
    fun hitsIncludeFolderPathAndHideLast() {
        val hits = BoardFinder.hits("wa", words, folders, hidden = setOf("water"))
        val water = hits.first { it.id == "water" }
        assertEquals(listOf("Food"), water.pathNames)
        assertEquals(listOf("food"), water.pathIds)
        assertEquals("Home › Food", water.pathText)
        assertTrue(water.isHidden)
        val food = BoardFinder.hits("food", words, folders).first { it.kind == SearchHit.Kind.FOLDER }
        assertEquals("Food", food.label)
        assertTrue(food.pathNames.isEmpty())
        assertEquals("Home", food.pathText)
    }

    @Test
    fun blankQueryIsEmpty() {
        assertTrue(BoardFinder.hits("  ", words, folders).isEmpty())
    }

    @Test
    fun guideFromHomeOpensTheFolderThenTheWord() {
        val hit = BoardFinder.hits("water", words, folders).single()
        val steps = BoardFinder.guideSteps(hit, currentPath = emptyList())
        assertEquals(2, steps.size)
        assertEquals(SearchGuideStep.OpenFolder("food", "Food"), steps[0])
        assertEquals(SearchGuideStep.TapWord("water", "water"), steps[1])
    }

    @Test
    fun guideFromAnotherFolderGoesHomeFirst() {
        val hit = BoardFinder.hits("apple", words, folders).single()
        val steps = BoardFinder.guideSteps(hit, currentPath = listOf("toys"))
        assertEquals(SearchGuideStep.Home, steps[0])
        assertEquals(SearchGuideStep.OpenFolder("food", "Food"), steps[1])
        assertEquals(SearchGuideStep.OpenFolder("snacks", "Snacks"), steps[2])
        assertEquals(SearchGuideStep.TapWord("apple", "apple"), steps[3])
    }

    @Test
    fun guideFromAParentOnlyOpensTheRemainingFolders() {
        val hit = BoardFinder.hits("apple", words, folders).single()
        val steps = BoardFinder.guideSteps(hit, currentPath = listOf("food"))
        assertFalse(steps.any { it is SearchGuideStep.Home })
        assertEquals(SearchGuideStep.OpenFolder("snacks", "Snacks"), steps[0])
        assertEquals(SearchGuideStep.TapWord("apple", "apple"), steps[1])
    }

    @Test
    fun recentsCapAndMoveToFront() {
        val filled = (1..25).fold(emptyList<String>()) { acc, n -> BoardFinder.recordRecent("q$n", acc) }
        assertEquals(BoardFinder.RECENT_CAP, filled.size)
        assertEquals("q25", filled.first())
        assertEquals("q6", filled.last())
        val moved = BoardFinder.recordRecent("q10", filled)
        assertEquals("q10", moved.first())
        assertEquals(1, moved.count { it == "q10" })
    }
}
