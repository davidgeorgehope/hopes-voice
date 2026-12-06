package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardJson
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * The iOS fixes the TLA+ models found (docs/models, #152 #153 #155 #156), checked against the Android code paths.
 * #156: an unreadable saved board must not leave an empty board offline.
 */
class ModelFixesParityTest {
    @Test
    fun unreadableSavedBoardOfflineStillShowsABoard() = runTest {
        val dir = Files.createTempDirectory("hv-corrupt-").toFile()
        val store = AssetStore(dir)
        store.saveBoard(BoardJson.decodeBoard(BundledFixtures.ROOT_JSON))
        File(dir, "boards.json").writeText("{ not json")
        val offline = FallbackBoardRepository(
            api = ApiBoardRepository(baseUrl = "http://127.0.0.1:1"),
            fixture = BundledFixtures.repository(),
            store = store,
        )
        val session = BoardSession(repository = offline, speaker = RecordingSpeaker())
        session.loadHome()
        assertEquals(BoardSource.FIXTURE, session.state.source)
        assertTrue("board is empty", session.state.items.isNotEmpty())
        assertEquals(null, session.state.error)
    }
}
