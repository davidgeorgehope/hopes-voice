package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardJson
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.nio.file.Files

class BoardPersistenceTest {
    @Test
    fun encodeBoardRoundTripsContractJson() {
        val original = BoardJson.decodeBoard(BundledFixtures.ROOT_JSON)
        val encoded = BoardJson.encodeBoard(original)
        val again = BoardJson.decodeBoard(encoded)
        assertEquals(original.folderId, again.folderId)
        assertEquals(original.count, again.count)
        assertEquals(original.items.map { it.slug }, again.items.map { it.slug })
        assertEquals(original.items.map { it.imageUrl }, again.items.map { it.imageUrl })
    }

    @Test
    fun offlineColdStartRestoresSavedBoardInsteadOfFixture() = runTest {
        val store = AssetStore(Files.createTempDirectory("hv-board-").toFile())
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setBody(LIVE_ROOT_JSON).setResponseCode(200))
            val api = ApiBoardRepository(baseUrl = server.url("/").toString().trimEnd('/'))
            val first = FallbackBoardRepository(
                api = api,
                fixture = BundledFixtures.repository(),
                store = store,
            )
            val speaker = RecordingSpeaker()
            val session = BoardSession(repository = first, speaker = speaker)
            session.loadHome()
            assertEquals(BoardSource.API, session.state.source)
            // Live board has a real "help" button; the fixture only has a core:help tile.
            val liveHelp = session.state.items.first { it.displayName.equals("help", ignoreCase = true) } as BoardItem.Word
            assertEquals("help", liveHelp.card.slug)
            assertEquals("/assets/help/image.png", liveHelp.card.imageUrl)
        }

        val offline = FallbackBoardRepository(
            api = ApiBoardRepository(baseUrl = "http://127.0.0.1:1"),
            fixture = BundledFixtures.repository(),
            store = store,
        )
        val session = BoardSession(repository = offline, speaker = RecordingSpeaker())
        session.loadHome()
        assertEquals(BoardSource.CACHE, session.state.source)
        val cachedHelp = session.state.items.first { it.displayName.equals("help", ignoreCase = true) } as BoardItem.Word
        assertEquals("help", cachedHelp.card.slug)
        assertEquals("/assets/help/image.png", cachedHelp.card.imageUrl)
        val fixture = BoardJson.decodeBoard(BundledFixtures.ROOT_JSON)
        assertNull(fixture.items.firstOrNull { it.slug == "help" })
    }

    @Test
    fun offlineWithoutCacheFallsBackToFixture() = runTest {
        val store = AssetStore(Files.createTempDirectory("hv-empty-").toFile())
        val offline = FallbackBoardRepository(
            api = ApiBoardRepository(baseUrl = "http://127.0.0.1:1"),
            fixture = BundledFixtures.repository(),
            store = store,
        )
        val session = BoardSession(repository = offline, speaker = RecordingSpeaker())
        session.loadHome()
        assertEquals(BoardSource.FIXTURE, session.state.source)
        val want = session.state.items.first { it.displayName.equals("want", ignoreCase = true) } as BoardItem.Word
        assertEquals("want", want.card.slug)
        val help = session.state.items.first { it.displayName.equals("help", ignoreCase = true) } as BoardItem.Word
        assertEquals("core:help", help.card.slug)
        assertEquals("", help.card.imageUrl)
    }

    companion object {
        const val LIVE_ROOT_JSON = """
        {
          "items": [
            {
              "kind": "folder",
              "word": "Food",
              "slug": "food",
              "name": "Food",
              "image_url": "/system/folder.png",
              "folder_id": null,
              "children": ["juice", "ice-cream"]
            },
            {
              "kind": "word",
              "word": "help",
              "slug": "help",
              "image_url": "/assets/help/image.png",
              "audio_url": "/assets/help/audio.mp3",
              "folder_id": null
            }
          ],
          "folder_id": null,
          "count": 2
        }
        """
    }
}
