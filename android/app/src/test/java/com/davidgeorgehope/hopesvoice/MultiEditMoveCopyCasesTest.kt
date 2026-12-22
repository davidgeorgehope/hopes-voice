package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** tests/shared/cases/multi-edit-move-copy.json (#175): the same cases iOS BoardMultiEditTests checks. */
class MultiEditMoveCopyCasesTest {
    private fun strings(a: JsonArray?) = a?.map { it.jsonPrimitive.content }.orEmpty()

    @Test
    fun sharedMultiEditMoveCopyCases() = runTest {
        val shared = Json.parseToJsonElement(File("../../tests/shared/cases/multi-edit-move-copy.json").readText()).jsonObject
        val cases = shared["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.isNotEmpty())
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            val s = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker())
            s.loadHome()
            val drinks = s.addFolderButton(shared["add_folder"]!!.jsonPrimitive.content)!!.slug
            s.reloadVisibleBoard()
            fun shown() = s.state.items.map { if (it is com.davidgeorgehope.hopesvoice.data.BoardItem.Folder) "folder:" + it.slug else it.slug }
            suspend fun go(board: String) {
                s.goHome()
                when (board) {
                    "home" -> {}
                    "drinks" -> s.openFolder(FolderCard(slug = drinks, name = "Drinks"))
                    else -> s.openFolder(FolderCard(slug = board, name = board))
                }
            }
            fun real(x: String) = if (x == "folder:drinks") "folder:$drinks" else x
            for (stepEl in c["steps"]!!.jsonArray) {
                val step = stepEl.jsonObject
                when (step["do"]!!.jsonPrimitive.content) {
                    "open" -> go(step["board"]!!.jsonPrimitive.content)
                    "copy" -> s.copyItems(strings(step["ids"]?.jsonArray))
                    "paste" -> s.pasteClipboard(copied)
                    "move" -> {
                        val to = step["to"]!!.jsonPrimitive.content
                        s.moveItems(strings(step["ids"]?.jsonArray), if (to == "home") null else if (to == "drinks") drinks else to)
                    }
                }
                if (step["do"]!!.jsonPrimitive.content == "copy") copied = s.copyItems(strings(step["ids"]?.jsonArray))
            }
            suspend fun check(expect: kotlinx.serialization.json.JsonObject, phase: String) {
                for ((board, rulesEl) in expect) {
                    go(board)
                    val items = shown()
                    val rules = rulesEl.jsonObject
                    for (want in strings(rules["present"]?.jsonArray)) {
                        assertTrue("$id $phase: $board should show $want, shows $items", real(want) in items)
                    }
                    for (unwanted in strings(rules["absent"]?.jsonArray)) {
                        assertFalse("$id $phase: $board should not show $unwanted, shows $items", real(unwanted) in items)
                    }
                }
            }
            check(c["expect"]!!.jsonObject, "after")
            c["undo_expect"]?.jsonObject?.let {
                s.undoMultiEdit()
                check(it, "after undo")
            }
        }
    }

    @Test
    fun folderMoveIntoItselfByPlainSlugIsRefused() = runTest {
        val s = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker())
        s.loadHome()
        s.moveItems(listOf("folder:food"), "food")
        assertTrue("folder:food" in s.state.items.map { if (it is com.davidgeorgehope.hopesvoice.data.BoardItem.Folder) "folder:" + it.slug else it.slug })
    }

    @Test
    fun membershipSurvivesARelaunch() = runTest {
        val dir = java.nio.file.Files.createTempDirectory("hv-multi-relaunch-").toFile()
        val file = File(dir, "overlays.json")
        val a = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            overlays = com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore(file),
        )
        a.loadHome()
        a.openFolder(FolderCard(slug = "food", name = "Food"))
        a.moveItems(listOf("juice"), null)
        val b = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            overlays = com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore(file),
        )
        b.loadHome()
        assertTrue("juice" in b.state.items.map { it.slug })
        b.openFolder(FolderCard(slug = "food", name = "Food"))
        assertFalse("juice" in b.state.items.map { it.slug })
    }

    private var copied: List<com.davidgeorgehope.hopesvoice.board.ClipboardItem> = emptyList()
}
