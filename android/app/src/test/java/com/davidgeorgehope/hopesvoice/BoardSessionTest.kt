package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.board.CoreWords
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BoardSessionTest {
    @Test
    fun homeLoadsCoreWordsThenFoldersFromFixture() = runTest {
        val speaker = RecordingSpeaker()
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker)
        session.loadHome()

        assertNull(session.state.folderId)
        assertEquals(37, session.state.items.size)
        assertEquals("I", session.state.items[0].displayName)
        assertEquals("want", (session.state.items[2] as BoardItem.Word).card.slug)
        val food = session.state.items.last() as BoardItem.Folder
        assertEquals("food", food.folder.slug)
        assertEquals(CoreWords.WORDS.size + 1, session.state.items.size)
    }

    @Test
    fun tapWordAddsChipAndSpeaksOnTap() = runTest {
        val speaker = RecordingSpeaker()
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker)
        session.loadHome()
        val want = session.state.items[2] as BoardItem.Word
        session.tapWord(want.card)

        assertEquals(listOf("want"), session.state.strip.chips.map { it.spokenText })
        assertEquals(listOf("want"), speaker.spoken)
        assertEquals("want", session.state.lastSpoken)
    }

    @Test
    fun speakClearAndBackspace() = runTest {
        val speaker = RecordingSpeaker()
        // Clear after speak is on for a new profile (as iOS); this test keeps the sentence to try Back and Clear.
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = speaker,
            settings = MessageBarSettings.DEFAULT.copy(clearAfterSpeak = false),
        )
        session.loadHome()
        val i = session.state.items[0] as BoardItem.Word
        val want = session.state.items[2] as BoardItem.Word
        session.tapWord(i.card)
        session.tapWord(want.card)
        speaker.spoken.clear()

        session.speakBar()
        assertEquals(listOf("I want"), speaker.spoken)
        assertEquals("I want", session.state.strip.spokenSentence)

        session.backspace()
        assertEquals(listOf("I"), session.state.strip.chips.map { it.spokenText })

        session.clear()
        assertTrue(session.state.strip.isEmpty)
    }

    @Test
    fun clearAfterSpeakEmptiesTheBar() = runTest {
        val speaker = RecordingSpeaker()
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = speaker,
            settings = MessageBarSettings(speakOnTap = false, speakOnBarTap = true, clearAfterSpeak = true),
        )
        session.loadHome()
        session.tapWord((session.state.items[0] as BoardItem.Word).card)
        assertTrue(speaker.spoken.isEmpty())
        session.speakBar()
        assertEquals(listOf("I"), speaker.spoken)
        assertTrue(session.state.strip.isEmpty)
    }

    @Test
    fun openFolderLoadsChildrenAndHomeReturns() = runTest {
        val speaker = RecordingSpeaker()
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker)
        session.loadHome()
        val food = session.state.items.last() as BoardItem.Folder
        session.openFolder(food.folder)

        assertEquals("food", session.state.folderId)
        assertEquals("Food", session.state.title)
        assertEquals(listOf("juice", "ice-cream"), session.state.items.map { it.slug })

        session.tapWord((session.state.items[0] as BoardItem.Word).card)
        assertEquals("juice", session.state.strip.spokenSentence)

        session.goHome()
        assertNull(session.state.folderId)
        assertEquals("Hope's Voice", session.state.title)
        assertEquals("juice", session.state.strip.spokenSentence)
    }

    @Test
    fun fallbackUsesFixtureWhenApiFails() = runTest {
        val speaker = RecordingSpeaker()
        val repository = FallbackBoardRepository(
            api = ApiBoardRepository(baseUrl = "http://127.0.0.1:1"),
            fixture = BundledFixtures.repository(),
        )
        val session = BoardSession(repository = repository, speaker = speaker)
        session.loadHome()
        assertEquals(BoardSource.FIXTURE, session.state.source)
        assertEquals("I", session.state.items[0].displayName)
    }

    @Test
    fun fetchBoardHitsContractPathAndQuery() = runTest {
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setBody(BundledFixtures.ROOT_JSON).setResponseCode(200))
            server.enqueue(MockResponse().setBody(BundledFixtures.FOOD_JSON).setResponseCode(200))
            val api = ApiBoardRepository(baseUrl = server.url("/").toString().trimEnd('/'))
            val speaker = RecordingSpeaker()
            val session = BoardSession(repository = api, speaker = speaker)
            session.loadHome()

            val root = server.takeRequest()
            assertEquals("GET", root.method)
            assertEquals("/v1/board", root.path)

            val food = session.state.items.last() as BoardItem.Folder
            session.openFolder(food.folder)
            val folder = server.takeRequest()
            assertEquals("GET", folder.method)
            assertEquals("/v1/board?folder_id=food", folder.path)
            assertEquals(BoardSource.API, session.state.source)
        }
    }
}
