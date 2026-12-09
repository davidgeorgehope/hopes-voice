package com.davidgeorgehope.hopesvoice

import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.davidgeorgehope.hopesvoice.data.FolderLinks
import com.davidgeorgehope.hopesvoice.data.SearchableFolder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * tests/shared/cases/editor-folder-link.json on an emulator (#174): in Edit, Add folder offers the
 * folders already on the board; picking one makes a button that opens that folder (no new folder),
 * and it still does after a relaunch. Synthetic words only. Screenshots go to files/folder-link/.
 */
@RunWith(AndroidJUnit4::class)
class FolderLinkUiTest {
    @get:Rule
    val compose: ComposeTestRule = createEmptyComposeRule()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val target = instrumentation.targetContext
    private val shared = Json.parseToJsonElement(
        instrumentation.context.assets.open("cases/editor-folder-link.json").bufferedReader(Charsets.UTF_8).use { it.readText() },
    ).jsonObject

    // The sheet merges its children, so look in the unmerged tree.
    private fun has(t: String) = compose.onAllNodes(hasTestTag(t), useUnmergedTree = true).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()
    private fun tag(t: String) = compose.onAllNodes(hasTestTag(t), useUnmergedTree = true).onFirst()
    private fun waitFor(t: String) = compose.waitUntil(15_000) { has(t) }
    private fun tap(t: String) { waitFor(t); tag(t).performTouchInput { click() }; compose.waitForIdle() }

    private fun tileMatcher(kind: String, label: String) = SemanticsMatcher("$kind tile $label") { node ->
        val t = node.config.getOrNull(SemanticsProperties.TestTag) ?: return@SemanticsMatcher false
        t.startsWith("tile-") && node.config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ") == "$kind $label"
    }
    private fun tileCount(kind: String, label: String): Int {
        val m = tileMatcher(kind, label)
        if (compose.onAllNodes(m).fetchSemanticsNodes(atLeastOneRootRequired = false).isEmpty()) {
            runCatching { compose.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(m) }
        }
        return compose.onAllNodes(m).fetchSemanticsNodes(atLeastOneRootRequired = false).size
    }
    private fun waitTile(kind: String, label: String) = compose.waitUntil(15_000) { tileCount(kind, label) > 0 }
    private fun tapTile(kind: String, label: String) {
        waitTile(kind, label)
        compose.onAllNodes(tileMatcher(kind, label)).onFirst().performTouchInput { click() }
        compose.waitForIdle()
    }
    private fun anyTile() = compose.onAllNodes(SemanticsMatcher("tile") { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("tile-") == true })
        .fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()

    private fun screenshot(name: String) {
        Thread.sleep(600); compose.waitForIdle()
        val dir = File(target.getExternalFilesDir(null), "folder-link").apply { mkdirs() }
        instrumentation.uiAutomation.takeScreenshot()?.let { bmp ->
            File(dir, name).outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
    }

    private fun addItem(button: String, text: String) {
        tap(button); waitFor("addItemField")
        tag("addItemField").performTextInput(text)
        tap("addItemConfirm")
        compose.waitUntil(10_000) { !has("addItemSheet") }
    }

    @Test
    fun sharedChoiceOrder() {
        val folders = shared["folders"]!!.jsonArray.map { it.jsonObject }
            .map { SearchableFolder(id = it["id"]!!.jsonPrimitive.content, name = it["name"]!!.jsonPrimitive.content, parentId = null) }
        val links = listOf(SearchableFolder(id = folders.first().id, name = "A link button", parentId = null, canonical = false))
        assertEquals(shared["choices"]!!.jsonArray.map { it.jsonPrimitive.content }, FolderLinks.choices(folders + links).map { it.id })
        assertEquals(shared["heading"]!!.jsonPrimitive.content, FolderLinks.HEADING)
        assertEquals(shared["new_folder"]!!.jsonPrimitive.content, FolderLinks.NEW_FOLDER)
    }

    @Test
    fun newFolderButtonOpensAnExistingFolder() {
        val ui = shared["ui"]!!.jsonObject
        val folder = ui["folder"]!!.jsonPrimitive.content
        val word = ui["word_inside"]!!.jsonPrimitive.content
        val linkLabel = ui["link_label"]!!.jsonPrimitive.content
        target.filesDir.listFiles()?.forEach { it.deleteRecursively() }
        target.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
        File(target.getExternalFilesDir(null), "folder-link").deleteRecursively()
        val intent = Intent(target, MainActivity::class.java).putExtra(MainActivity.API_BASE_URL_EXTRA, "http://127.0.0.1:9")
        ActivityScenario.launch<MainActivity>(intent).use {
            compose.waitUntil(40_000) { anyTile() }
            tag("boardTitle").performTouchInput { longClick() }
            waitFor("caregiverBar")
            Thread.sleep(1000); compose.waitForIdle()
            if (has("checklistDismiss")) tap("checklistDismiss")
            if (has("hintDismiss")) tap("hintDismiss")
            tap("editButton"); waitFor("addFolderButton")

            // A new folder (the first choice is the default), with one word inside it.
            addItem("addFolderButton", folder)
            waitTile("Folder", folder)
            tap("editButton")
            tapTile("Folder", folder)
            waitFor("homeButton")
            tap("editButton"); waitFor("addWordButton")
            addItem("addWordButton", word)
            waitTile("Word", word)
            tap("editButton")
            tap("homeButton")
            waitTile("Folder", folder)

            // Add folder again: the existing folder is offered; pick it and keep our own label.
            tap("editButton"); waitFor("addFolderButton")
            tap("addFolderButton"); waitFor("editorFolderLink")
            tag("folderLinkNew").assertIsSelected()
            val linkTag = "folderLink-local-${folder.lowercase()}"
            tap(linkTag)
            tag(linkTag).assertIsSelected()
            tag("addItemField").performTextClearance()
            tag("addItemField").performTextInput(linkLabel)
            // Back closes the on-screen keyboard (only) so the screenshot shows the choices.
            instrumentation.uiAutomation.executeShellCommand("input keyevent 4").close()
            Thread.sleep(800); compose.waitForIdle()
            assertTrue("the sheet stays open", has("editorFolderLink"))
            screenshot("01-add-folder-opens-existing.png")
            tap("addItemConfirm")
            compose.waitUntil(10_000) { !has("addItemSheet") }
            waitTile("Folder", linkLabel)
            assertEquals("no second $folder folder", 1, tileCount("Folder", folder))
            screenshot("02-link-button-on-board.png")

            // The link button opens the existing folder: its word is there.
            tap("editButton")
            tapTile("Folder", linkLabel)
            waitTile("Word", word)
            screenshot("03-link-opens-existing-folder.png")
            tap("homeButton")
            waitTile("Folder", linkLabel)
        }
        // Relaunch: the link is kept.
        ActivityScenario.launch<MainActivity>(intent).use {
            compose.waitUntil(40_000) { anyTile() }
            if (has("homeButton")) tap("homeButton")
            tapTile("Folder", linkLabel)
            waitTile("Word", word)
            assertTrue(has("homeButton"))
        }
    }
}
