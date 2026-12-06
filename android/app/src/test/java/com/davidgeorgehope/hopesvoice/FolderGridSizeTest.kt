package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.FolderGridSize
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** A folder on the default board can have its own columns and rows (#163). Mirrors iOS FolderGridSizeUITests. */
class FolderGridSizeTest {
    private val dir: File = Files.createTempDirectory("hv-fgrid-").toFile()
    private fun launch() = BoardSession(
        repository = BundledFixtures.repository(),
        speaker = RecordingSpeaker(),
        preferences = FileProfilePreferencesStore(File(dir, "preferences.json")),
    )

    @Test
    fun folderGetsItsOwnColumnsAndHomeKeepsTheBoardSize() = runTest {
        val first = launch()
        first.restoreLastBoard()
        first.setGridSize(columns = 3, rows = 4)
        first.openFolder(first.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.name == "Food" }.folder)
        assertEquals("a folder starts on the board size", null, first.state.folderGridSize)
        first.setFolderGridColumns(4)
        assertEquals(FolderGridSize(columns = 4, rows = 4), first.state.folderGridSize)
        first.setFolderGridRows(5)
        assertEquals(FolderGridSize(columns = 4, rows = 5), first.state.folderGridSize)

        first.goHome()
        assertEquals("home sizes the whole board", null, first.state.folderGridSize)
        assertEquals(3, first.state.gridColumnsSetting)
        first.openFolder(first.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.name == "Food" }.folder)
        assertEquals(FolderGridSize(4, 5), first.state.folderGridSize)

        val again = launch()
        again.restoreLastBoard()
        assertEquals("food", again.state.folderId)
        assertEquals("the folder size survives a relaunch", FolderGridSize(4, 5), again.state.folderGridSize)
        again.clearFolderGridSize()
        assertEquals("Use board size puts the folder back on the board size", null, again.state.folderGridSize)
        again.setFolderGridColumns(99)
        assertEquals(8, again.state.folderGridSize!!.columns)
    }
}
