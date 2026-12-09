package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardItemKind
import com.davidgeorgehope.hopesvoice.data.BoardPayloadItem
import com.davidgeorgehope.hopesvoice.data.BoardResponse
import com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.FolderLinks
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Button editor folder link (#174): tests/shared/cases/editor-folder-link.json, the data iOS EditBoardTests checks. */
class FolderLinkTest {
    private val shared = Json.parseToJsonElement(File("../../tests/shared/cases/editor-folder-link.json").readText()).jsonObject
    private val folders = shared["folders"]!!.jsonArray.map { it.jsonObject }
    private val expectedChoices = shared["choices"]!!.jsonArray.map { it.jsonPrimitive.content }

    private fun repository(): MemoryBoardRepository {
        val items = folders.map { f ->
            val id = f["id"]!!.jsonPrimitive.content
            val name = f["name"]!!.jsonPrimitive.content
            BoardPayloadItem(
                kind = BoardItemKind.FOLDER, slug = id, word = name, imageUrl = "/system/folder.png", audioUrl = null,
                folderId = null, children = emptyList(), name = name, createdAt = null,
            )
        }
        val boards = mapOf("" to BoardResponse(items = items, folderId = null, count = items.size)) +
            items.associate { it.slug to BoardResponse(items = emptyList(), folderId = it.slug, count = 0) }
        return MemoryBoardRepository(boards)
    }

    private fun folderButtons(session: BoardSession) = session.state.items.filterIsInstance<BoardItem.Folder>()

    @Test
    fun labelsMatchIos() {
        assertEquals(shared["heading"]!!.jsonPrimitive.content, FolderLinks.HEADING)
        assertEquals(shared["new_folder"]!!.jsonPrimitive.content, FolderLinks.NEW_FOLDER)
    }

    @Test
    fun choicesAreEveryFolderOnceByName() = runTest {
        val session = BoardSession(repository = repository(), speaker = RecordingSpeaker(), overlays = MemoryBoardOverlayStore())
        session.loadHome()
        assertEquals(expectedChoices, session.folderLinkChoices().map { it.id })
        // A link button opens a folder; it is not a folder of its own.
        session.addFolderButton("Snacks", expectedChoices.first())
        session.reloadVisibleBoard()
        assertEquals(expectedChoices, session.folderLinkChoices().map { it.id })
    }

    @Test
    fun sharedAddCases() = runTest {
        val cases = shared["add"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 4)
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            val label = c["label"]!!.jsonPrimitive.content
            val link = c["link"]!!.jsonPrimitive.contentOrNull
            val opens = c["opens"]!!.jsonPrimitive.content
            val file = Files.createTempDirectory("hv-link-").toFile().resolve("overlays.json")
            val session = BoardSession(repository = repository(), speaker = RecordingSpeaker(), overlays = FileBoardOverlayStore(file))
            session.loadHome()
            val before = session.folderLinkChoices().map { it.id }
            val added = session.addFolderButton(label, link)!!
            session.reloadVisibleBoard()
            val button = folderButtons(session).single { it.slug == added.slug }
            assertEquals(id, label, button.displayName)
            val after = session.folderLinkChoices().map { it.id }
            if (opens == "new") {
                assertNull(id, button.folder.targetId)
                assertEquals(id, (before + added.slug).sorted(), after.sorted())
                continue
            }
            assertEquals(id, opens, button.folder.targetId)
            assertEquals("$id: no new folder", before, after)
            session.openFolder(button.folder)
            assertEquals(id, opens, session.state.folderId)

            // Relaunch: the button is still there and still opens the same folder.
            val again = BoardSession(repository = repository(), speaker = RecordingSpeaker(), overlays = FileBoardOverlayStore(file))
            again.loadHome()
            val kept = folderButtons(again).single { it.slug == added.slug }
            assertEquals(id, opens, kept.folder.targetId)
            assertEquals(id, label, kept.displayName)
            again.openFolder(kept.folder)
            assertEquals(id, opens, again.state.folderId)
            assertEquals("$id: still no new folder", before, again.folderLinkChoices().map { it.id })
        }
    }

    @Test
    fun deletingALinkButtonLeavesItsFolder() = runTest {
        val session = BoardSession(repository = repository(), speaker = RecordingSpeaker(), overlays = MemoryBoardOverlayStore())
        session.loadHome()
        val added = session.addFolderButton("Snacks", "food")!!
        session.editor.delete(added.slug)
        session.reloadVisibleBoard()
        assertTrue(folderButtons(session).none { it.slug == added.slug })
        assertTrue(folderButtons(session).any { it.slug == "food" })
        assertEquals(expectedChoices, session.folderLinkChoices().map { it.id })
    }
}
