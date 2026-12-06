package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardResponse
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Ignore
import org.junit.Test

/**
 * A home-board load that is still waiting on the network when a board is imported must not, when it finally answers,
 * put the old board back on screen over the import. Seen in the shared spec on a phone emulator (folders / import).
 */
class LoadRaceTest {
    private class SlowRepository : BoardRepository {
        val answer = CompletableDeferred<Unit>()
        private val fixture = BundledFixtures.repository()
        override suspend fun fetchBoard(folderId: String?): BoardResponse {
            answer.await()
            return fixture.fetchBoard(folderId)
        }
    }

    @Ignore("#171: fails today; remove with the fix")
    @Test
    fun aSlowLoadStartedBeforeAnImportDoesNotReplaceTheImportedBoard() = runTest {
        val repo = SlowRepository()
        val session = BoardSession(repository = repo, speaker = RecordingSpeaker())
        val startup = launch { session.loadHome() } // the app's first load, waiting on the network
        runCurrent()
        val sample = javaClass.classLoader!!.getResource("sample.board.json")!!.readText()
        session.importBoard(BoardImport.decodeAndValidate(sample))
        session.loadHome()
        assertEquals(BoardSource.IMPORTED, session.state.source)
        repo.answer.complete(Unit) // the startup load answers late
        startup.join()
        assertEquals("the late startup load replaced the imported board", BoardSource.IMPORTED, session.state.source)
    }
}
