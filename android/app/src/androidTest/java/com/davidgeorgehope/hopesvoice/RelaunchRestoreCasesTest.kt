package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.AfterWordKind
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.ButtonFollowUp
import com.davidgeorgehope.hopesvoice.data.FixtureBoardRepository
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Relaunch restores every saved folder stop that still exists, including stops an after-word jump made (#195):
 * tests/shared/cases/relaunch-restore.json on a device or emulator (the JVM test test/RelaunchRestoreCasesTest
 * runs the same cases).
 */
@RunWith(AndroidJUnit4::class)
class RelaunchRestoreCasesTest {
    private val shared = Json.parseToJsonElement(
        InstrumentationRegistry.getInstrumentation().context.assets.open("cases/relaunch-restore.json")
            .bufferedReader(Charsets.UTF_8).use { it.readText() },
    ).jsonObject
    private val allFolders = shared["folders"]!!.jsonArray.associate {
        it.jsonObject["id"]!!.jsonPrimitive.content to it.jsonObject["parent"]?.jsonPrimitive?.content?.takeIf { p -> p != "null" }
    }

    private fun quoted(id: String?) = if (id == null) "null" else "\"$id\""

    private fun board(folderId: String?, items: List<String>) =
        """{"items": [${items.joinToString(",")}], "folder_id": ${quoted(folderId)}, "count": ${items.size}}"""

    private fun folderCell(id: String, parent: String?) =
        """{"kind": "folder", "word": "Folder $id", "slug": "$id", "name": "Folder $id", """ +
            """"image_url": "/system/folder.png", "folder_id": ${quoted(parent)}, "children": []}"""

    private fun wordCell(slug: String, folder: String?) =
        """{"kind": "word", "word": "$slug", "slug": "$slug", "image_url": "/assets/$slug/image.png", """ +
            """"audio_url": "/assets/$slug/audio.mp3", "folder_id": ${quoted(folder)}}"""

    private fun repository(listed: Set<String>): FixtureBoardRepository {
        val boards = mutableMapOf<String, String>()
        val root = listOf(wordCell("hello", null)) + listed.filter { allFolders[it] == null }.map { folderCell(it, null) }
        for (id in listed) {
            val inside = listed.filter { allFolders[it] == id }.map { folderCell(it, id) }
            boards[id] = board(id, listOf(wordCell("word-$id", id)) + inside)
        }
        return FixtureBoardRepository(rootJson = board(null, root), folders = boards)
    }

    private val jumps = BoardOverlays(
        followUps = allFolders.keys.associate { "jump-$it" to ButtonFollowUp(after = AfterWord(AfterWordKind.FOLDER, it)) },
    )

    private fun JsonObject.list(key: String) = this[key]!!.jsonArray.map { it.jsonPrimitive.content }

    @Test
    fun sharedRelaunchRestoreCases() = runBlocking {
        val cases = shared["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 5)
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            val preferences = MemoryProfilePreferencesStore()
            val overlays = MemoryBoardOverlayStore(jumps)
            fun launch(listed: Set<String>) =
                BoardSession(repository = repository(listed), speaker = RecordingSpeaker(), preferences = preferences, overlays = overlays)
            var session = launch(allFolders.keys)
            session.restoreLastBoard()
            for (step in c["steps"]!!.jsonArray.map { it.jsonObject }) {
                when {
                    "open" in step -> {
                        val slug = step["open"]!!.jsonPrimitive.content
                        val cell = session.state.items.filterIsInstance<BoardItem.Folder>().firstOrNull { it.slug == slug }
                        assertNotNull("$id: folder $slug is not on the open board", cell)
                        session.openFolder(cell!!.folder)
                    }
                    "jump" in step -> session.applyAfterWord("jump-${step["jump"]!!.jsonPrimitive.content}")
                    "back" in step -> session.goBack()
                    else -> throw AssertionError("$id: unknown step $step")
                }
            }
            assertEquals("$id: saved path", c.list("path"), preferences.read().openFolderPath.map { it.id })
            val after = c["folders_after"]?.let { c.list("folders_after").toSet() } ?: allFolders.keys
            session = launch(after)
            session.restoreLastBoard()
            val restored = c.list("restored")
            assertEquals("$id: restored path", restored, preferences.read().openFolderPath.map { it.id })
            assertEquals("$id: open board", restored.lastOrNull(), session.state.folderId)
            assertEquals("$id: Back offered", restored.isNotEmpty(), session.state.canGoBack)
            assertEquals("$id: load error", null, session.state.error)
        }
    }
}
