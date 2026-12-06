package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.CellStyle
import com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.FileImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.FileMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.FileSyncStore
import com.davidgeorgehope.hopesvoice.data.FileVoiceStore
import com.davidgeorgehope.hopesvoice.data.SyncState
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** A caregiver picks one button's color in the editor (#167); it survives relaunch and goes out with sync. */
class ButtonColorTest {
    @Test
    fun aButtonColorIsSavedShownAndSynced() = runTest {
        val dir: File = Files.createTempDirectory("hv-btncolor-").toFile()
        val prefs = FileProfilePreferencesStore(File(dir, "preferences.json"))
        val overlays = FileBoardOverlayStore(File(dir, "overlays.json"))
        fun launch() = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker(), preferences = prefs, overlays = overlays)
        val first = launch()
        first.loadHome()
        val slug = first.state.items.first().slug
        assertTrue(first.setButtonColor(slug, "#e06666"))
        assertEquals(CellStyle("E06666", CellStyle.DEFAULT.borderHex), first.state.styles[slug])
        assertFalse("not a color changes nothing", first.setButtonColor(slug, "red-ish"))

        val sync = FileSyncStore(
            dir = dir,
            overlays = overlays,
            imported = FileImportedBoardStore(File(dir, "import.json")),
            history = FileMessageHistoryStore(File(dir, "history.json")),
            assets = AssetStore(dir),
            voices = FileVoiceStore(File(dir, "assets")),
            preferences = prefs,
        )
        assertEquals("E06666", sync.snapshot(SyncState()).first.overlays.styles[slug]?.backgroundHex)

        val second = launch()
        second.loadHome()
        assertEquals("E06666", second.state.styles[slug]?.backgroundHex)
        assertTrue(second.setButtonColor(slug, null))
        assertEquals(null, prefs.read().colors.styles[slug])
        assertEquals(null, sync.snapshot(SyncState()).first.overlays.styles[slug])
    }

    @Test
    fun colorsThatOnlySyncKnewMoveIntoTheProfileOnce() {
        val dir: File = Files.createTempDirectory("hv-btncolor-mig-").toFile()
        File(dir, "sync-extras.json").writeText(
            com.davidgeorgehope.hopesvoice.data.SyncExtrasCodec.encode(
                com.davidgeorgehope.hopesvoice.data.SyncExtras(styles = mapOf("want" to CellStyle("E06666", "1C1A17"))),
            ),
        )
        val prefs = FileProfilePreferencesStore(File(dir, "preferences.json"))
        fun open() = FileSyncStore(
            dir = dir,
            overlays = FileBoardOverlayStore(File(dir, "overlays.json")),
            imported = FileImportedBoardStore(File(dir, "import.json")),
            history = FileMessageHistoryStore(File(dir, "history.json")),
            assets = AssetStore(dir),
            voices = FileVoiceStore(File(dir, "assets")),
            preferences = prefs,
        )
        open()
        assertEquals("E06666", prefs.read().colors.styles["want"]?.backgroundHex)
        prefs.write(prefs.read().let { it.copy(colors = it.colors.copy(styles = emptyMap())) })
        assertEquals("a cleared color is not brought back", null, open().snapshot(SyncState()).first.overlays.styles["want"])
    }
}
