package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.FileImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.FileMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.FileSyncStore
import com.davidgeorgehope.hopesvoice.data.FileSyncTokenStore
import com.davidgeorgehope.hopesvoice.data.FileVoiceStore
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryCardApi
import com.davidgeorgehope.hopesvoice.data.MemorySyncServer
import com.davidgeorgehope.hopesvoice.data.RecordedVoice
import com.davidgeorgehope.hopesvoice.data.SyncPlanner
import com.davidgeorgehope.hopesvoice.data.SyncWorker
import com.davidgeorgehope.hopesvoice.data.VoiceAddResult
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.io.path.createTempDirectory

class FileSyncStoreTest {
    private fun tempDir(): File = createTempDirectory("hv-sync").toFile().also { it.deleteOnExit() }

    private fun store(dir: File): FileSyncStore {
        dir.mkdirs()
        return FileSyncStore(
            dir = dir,
            overlays = FileBoardOverlayStore(File(dir, "overlays.json")),
            imported = FileImportedBoardStore(File(dir, "import.json")),
            history = FileMessageHistoryStore(File(dir, "history.json")),
            assets = AssetStore(dir),
            voices = FileVoiceStore(File(dir, "assets")),
            preferences = FileProfilePreferencesStore(File(dir, "preferences.json")),
        )
    }

    @Test
    fun tokenIsSavedPrivatelyAndCanBeCleared() {
        val file = File(tempDir(), "sync-token")
        val tokens = FileSyncTokenStore(file)
        assertNull(tokens.read())
        tokens.write("  secret-token  ")
        assertEquals("secret-token", tokens.read())
        assertTrue(file.isFile)
        tokens.write("   ")
        assertNull(tokens.read())
        assertFalse(file.exists())
    }

    @Test
    fun labelsAndARecordingSyncThroughTheFileStore() {
        val server = MemorySyncServer()
        val dirA = tempDir()
        val dirB = tempDir()
        val storeA = store(dirA)
        val storeB = store(dirB)
        FileBoardOverlayStore(File(dirA, "overlays.json")).write(BoardOverlays(labels = mapOf("more" to "Again")))
        FileVoiceStore(File(dirA, "assets")).write("juice", RecordedVoice.silentWav())
        val pushed = SyncWorker(storeA, deviceName = "A").sync("child1", server)
        assertTrue(pushed.pushed)
        val pulled = SyncWorker(storeB, deviceName = "B").sync("child1", server)
        assertTrue(pulled.hasPendingUpdate)
        val plan = SyncPlanner.applyPlan(storeB)
        assertNotNull(plan)
        SyncPlanner.writeAndCommit(storeB, plan!!.first)
        assertEquals(mapOf("more" to "Again"), FileBoardOverlayStore(File(dirB, "overlays.json")).read().labels)
        assertTrue(FileVoiceStore(File(dirB, "assets")).has("juice"))
        val reloaded = store(dirB)
        assertEquals(1, reloaded.loadState().baseVersion)
        assertNull(reloaded.loadState().pending)
    }

    @Test
    fun oldPreferencesDoNotSyncHistoryUntilACaregiverTurnsItOn() {
        val dir = tempDir()
        val file = File(dir, "preferences.json")
        file.writeText("""{"keepMessageHistory":true,"showRecents":true}""")
        val prefs = FileProfilePreferencesStore(file).read()
        assertFalse(prefs.syncsMessageHistory)
        assertTrue(prefs.keepMessageHistory)
    }
}

class VoiceAddSessionTest {
    @Test
    fun caregiverConfirmAddsALocalWordWithoutPostingWhenTheApiIsOffline() {
        val api = MemoryCardApi().apply { reachable = false }
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            overlays = MemoryBoardOverlayStore(),
            cardApi = api,
        )
        session.beginVoiceConfirm("add word juice")
        assertTrue(session.state.showVoiceConfirm)
        assertEquals("juice", session.state.voiceConfirmWord)
        session.setVoiceConfirmWord("mango")
        val result = session.confirmVoiceAdd()
        val created = result as VoiceAddResult.Created
        assertFalse(created.posted)
        assertTrue(created.localFallback)
        assertTrue(api.posts.isEmpty())
        assertEquals("mango", session.editor.current().addedWords.single().word)
        assertFalse(session.state.showVoiceConfirm)
    }

    @Test
    fun prefixOnlyTranscriptDoesNotOpenConfirm() {
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
        )
        session.beginVoiceConfirm("add word")
        assertFalse(session.state.showVoiceConfirm)
        assertEquals("I didn't catch a word. Try again.", session.state.voiceError)
    }
}
