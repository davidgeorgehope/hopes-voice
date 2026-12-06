package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * A relaunch reopens the folder that was open (#161, shared spec folders / relaunch-in-folder), and a saved folder
 * path survives only while its board still exists, so a removed board never strands the child in a missing folder (#152).
 */
class FolderRestoreTest {
    private val dir: File = Files.createTempDirectory("hv-restore-").toFile()
    private val sample = javaClass.classLoader!!.getResource("sample.board.json")!!.readText()

    private fun launch() = BoardSession(
        repository = BundledFixtures.repository(),
        speaker = RecordingSpeaker(),
        preferences = FileProfilePreferencesStore(File(dir, "preferences.json")),
        imported = FileImportedBoardStore(File(dir, "import.json")),
    )

    private fun BoardSession.folder(name: String): FolderCard =
        state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.name == name }.folder

    @Test
    fun importedBoardRelaunchesInTheOpenFolder() = runTest {
        val first = launch()
        first.importBoard(BoardImport.decodeAndValidate(sample))
        first.restoreLastBoard()
        first.openFolder(first.folder("Things"))
        assertEquals("food", first.state.folderId)

        val again = launch()
        again.restoreLastBoard()
        assertEquals("food", again.state.folderId)
        assertTrue("Back/Home should be offered", again.state.canGoBack)
        assertTrue(again.state.items.any { it.slug.isNotEmpty() })
        assertTrue("the strip starts empty", again.state.strip.chips.isEmpty())

        again.goHome()
        assertEquals(null, again.state.folderId)
        val third = launch()
        third.restoreLastBoard()
        assertEquals("Home after relaunch once the child went Home", null, third.state.folderId)
    }

    @Test
    fun defaultBoardRelaunchesInTheOpenFolder() = runTest {
        val first = launch()
        first.restoreLastBoard()
        first.openFolder(first.folder("Food"))
        assertEquals("food", first.state.folderId)
        val again = launch()
        again.restoreLastBoard()
        assertEquals("food", again.state.folderId)
        assertTrue(again.state.canGoBack)
    }

    @Test
    fun aSavedFolderWhoseBoardIsGoneRelaunchesOnHome() = runTest {
        val first = launch()
        first.importBoard(BoardImport.decodeAndValidate(sample))
        first.restoreLastBoard()
        first.openFolder(first.folder("Things"))
        // The saved folder's board no longer exists (removed or replaced board).
        File(dir, "preferences.json").let { f -> f.writeText(f.readText().replace("\"food\"", "\"gone\"")) }
        val again = launch()
        again.restoreLastBoard()
        assertEquals(null, again.state.folderId)
        assertFalse(again.state.canGoBack)
        assertTrue(again.state.items.isNotEmpty())
        assertEquals(null, again.state.error)
        val third = launch()
        third.restoreLastBoard()
        assertEquals("the stale path was dropped", null, third.state.folderId)
    }
}
