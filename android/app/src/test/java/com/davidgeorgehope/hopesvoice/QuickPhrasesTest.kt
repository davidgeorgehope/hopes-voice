package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileQuickPhrasesStore
import com.davidgeorgehope.hopesvoice.data.QuickPhrases
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Saved phrases a child says in one tap (#164). Mirrors iOS QuickPhrasesTests. */
class QuickPhrasesTest {
    @Test
    fun addPutsNewestFirstAndSkipsRepeatsAndBlanks() {
        var phrases = QuickPhrases(listOf("Yes"))
        phrases.add("  I   want   juice ").let { (next, added) -> assertTrue(added); phrases = next }
        phrases.add("i want JUICE").let { (next, added) -> assertFalse(added); phrases = next }
        phrases.add("   ").let { (next, added) -> assertFalse(added); phrases = next }
        assertEquals(listOf("I want juice", "Yes"), phrases.phrases)
        assertEquals(listOf("I want juice"), phrases.remove("Yes").phrases)
    }

    @Test
    fun phrasesAreSavedPerProfileAndNewProfilesGetStarters() {
        val root = Files.createTempDirectory("hv-phrases-").toFile()
        val child1 = FileQuickPhrasesStore(File(root, "child1/phrases.json"))
        assertEquals(QuickPhrases.STARTERS, child1.read())
        child1.write(QuickPhrases.STARTERS.add("Let's go to the park").first)
        assertEquals("Let's go to the park", FileQuickPhrasesStore(File(root, "child1/phrases.json")).read().phrases.first())
        assertEquals(QuickPhrases.STARTERS, FileQuickPhrasesStore(File(root, "child2/phrases.json")).read())
    }

    @Test
    fun startersMatchIos() {
        assertEquals(
            listOf("I need help", "I want more", "I'm all done", "Yes", "No", "Thank you", "I need a break", "I don't like that"),
            QuickPhrases.STARTERS.phrases,
        )
    }

    @Test
    fun aPhraseSpeaksAsOneSentenceWithWordsAroundAndGoesToHistory() = runTest {
        val speaker = RecordingSpeaker()
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker)
        session.loadHome()
        session.speakPhrase("I need help")
        assertEquals(listOf("I need help"), speaker.spoken)
        assertEquals("I need help", session.state.history.first().displayText)
        session.addPhraseToMessageBar("I need help")
        session.addTypedToMessageBar("now")
        assertEquals("I need help now", session.messageBarText())
        session.speakBar()
        assertEquals("I need help now", speaker.spoken.last())
        assertTrue(session.saveQuickPhrase("I need help now"))
        assertEquals("I need help now", session.state.quickPhrases.first())
        assertFalse(session.saveQuickPhrase("i need HELP now"))
        session.deleteQuickPhrase("I need help now")
        assertEquals(QuickPhrases.STARTERS.phrases, session.state.quickPhrases)
    }

    @Test
    fun phrasePicturesComeFromTheBoardsButtons() {
        val board = listOf("i", "want", "more", "help", "all", "done", "not", "like", "that", "can", "thank you", "you")
        val lookup: (String) -> WordCard? = { w -> if (w in board) WordCard(word = w, slug = w.replace(" ", "-"), imageUrl = "/assets/x.png", audioUrl = "") else null }
        fun words(p: String) = QuickPhrases.pictureCards(p, lookup).map { it.word }
        assertEquals(listOf("i", "want", "more"), words("I want more"))
        assertEquals(listOf("i", "help"), words("I need help"))
        assertEquals(listOf("i", "all", "done"), words("I'm all done!"))
        assertEquals(listOf("i", "not", "like", "that"), words("I don't like that"))
        assertEquals(listOf("i", "can", "not"), words("I can't"))
        assertEquals(listOf("thank you"), words("Thank you"))
        assertEquals(listOf("you"), words("you you you"))
        assertEquals(emptyList<String>(), words("Zebra"))
    }
}
