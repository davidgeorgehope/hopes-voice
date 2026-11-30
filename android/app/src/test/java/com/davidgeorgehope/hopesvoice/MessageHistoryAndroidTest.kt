package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.MemoryMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageHistory
import com.davidgeorgehope.hopesvoice.data.MessageHistoryGroup
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files
import java.util.Calendar
import java.util.TimeZone

class MessageHistoryAndroidTest {
    private fun part(slug: String, text: String = slug) = MessageHistoryItem.Part(slug, text)

    @Test
    fun speakBarRecordsAMessageAndReplayPutsItBack() = runTest {
        val history = MemoryMessageHistoryStore()
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            history = history,
        )
        session.loadHome()
        val i = session.state.items[0] as BoardItem.Word
        val want = session.state.items[2] as BoardItem.Word
        session.tapWord(i.card)
        session.tapWord(want.card)
        session.speakBar()
        assertEquals(1, history.read().size)
        assertEquals("I want", history.read()[0].displayText)

        session.clear()
        session.replayHistory(history.read()[0], speak = false)
        assertEquals(listOf("I", "want"), session.state.strip.chips.map { it.spokenText })
    }

    @Test
    fun keepingHistoryOffDoesNotRecord() = runTest {
        val prefs = MemoryProfilePreferencesStore(ProfilePreferences(keepMessageHistory = false))
        val history = MemoryMessageHistoryStore()
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            preferences = prefs,
            history = history,
        )
        session.loadHome()
        session.tapWord((session.state.items[0] as BoardItem.Word).card)
        session.speakBar()
        assertTrue(history.read().isEmpty())
    }

    @Test
    fun clearRemovesRowsButCapKeepsTheNewest() {
        val store = MemoryMessageHistoryStore()
        for (i in 0 until MessageHistory.CAP + 5) {
            val items = store.read()
            store.write(
                listOf(MessageHistoryItem(spokenAtMs = i.toLong(), parts = listOf(part("typed:$i", "word $i")))) + items,
            )
        }
        assertEquals(MessageHistory.CAP, store.read().size)
        assertEquals("word ${MessageHistory.CAP + 4}", store.read().first().displayText)
        store.write(emptyList())
        assertTrue(store.read().isEmpty())
    }

    @Test
    fun groupingTodayYesterdayAndEarlier() {
        val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
        cal.clear()
        cal.set(2026, Calendar.NOVEMBER, 28, 15, 0, 0)
        val now = cal.timeInMillis
        val today = MessageHistoryItem(spokenAtMs = now, parts = listOf(part("i", "I")))
        cal.add(Calendar.DAY_OF_YEAR, -1)
        val yesterday = MessageHistoryItem(spokenAtMs = cal.timeInMillis, parts = listOf(part("want", "want")))
        cal.add(Calendar.DAY_OF_YEAR, -4)
        val earlier = MessageHistoryItem(spokenAtMs = cal.timeInMillis, parts = listOf(part("more", "more")))
        val groups = MessageHistory.grouped(listOf(earlier, today, yesterday), nowMs = now, calendar = Calendar.getInstance(TimeZone.getTimeZone("UTC")))
        assertEquals(listOf(MessageHistoryGroup.TODAY, MessageHistoryGroup.YESTERDAY, MessageHistoryGroup.EARLIER), groups.map { it.group })
        assertEquals("I", groups[0].items[0].displayText)
        assertEquals("want", groups[1].items[0].displayText)
        assertEquals("more", groups[2].items[0].displayText)
    }

    @Test
    fun historySurvivesReload() {
        val file = Files.createTempDirectory("hv-hist-").toFile().resolve("history.json")
        val first = FileMessageHistoryStore(file)
        first.write(listOf(MessageHistoryItem(spokenAtMs = 10, parts = listOf(part("i", "I"), part("want", "want")))))
        val second = FileMessageHistoryStore(file)
        assertEquals("I want", second.read().first().displayText)
    }
}
