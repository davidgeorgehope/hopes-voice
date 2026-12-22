package com.davidgeorgehope.hopesvoice

import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Multi-edit Move, Copy and Paste on an emulator (#175), following tests/shared/cases/multi-edit-move-copy.json:
 * copy juice in an added Snacks folder and paste it into an added Drinks folder (juice stays in Snacks), then move juice out of
 * Snacks to Home and undo. Synthetic words only. Screenshots go to files/multi-edit/.
 */
@RunWith(AndroidJUnit4::class)
class MultiEditMoveCopyUiTest {
    @get:Rule
    val compose: ComposeTestRule = createEmptyComposeRule()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val target = instrumentation.targetContext

    private fun has(t: String) = compose.onAllNodes(hasTestTag(t), useUnmergedTree = true).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()
    private fun tag(t: String) = compose.onAllNodes(hasTestTag(t), useUnmergedTree = true).onFirst()
    private fun waitFor(t: String) = compose.waitUntil(15_000) { has(t) }
    private fun tap(t: String) { waitFor(t); tag(t).performTouchInput { click() }; compose.waitForIdle() }

    private fun tileMatcher(kind: String, label: String) = SemanticsMatcher("$kind tile $label") { node ->
        val t = node.config.getOrNull(SemanticsProperties.TestTag) ?: return@SemanticsMatcher false
        t.startsWith("tile-") && node.config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ")?.equals("$kind $label", ignoreCase = true) == true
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
        val dir = File(target.getExternalFilesDir(null), "multi-edit").apply { mkdirs() }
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

    private fun settle() { Thread.sleep(1200); compose.waitForIdle() }

    @Test
    fun copyPasteAndMoveWithUndo() {
        target.filesDir.listFiles()?.forEach { it.deleteRecursively() }
        target.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
        File(target.getExternalFilesDir(null), "multi-edit").deleteRecursively()
        val intent = Intent(target, MainActivity::class.java).putExtra(MainActivity.API_BASE_URL_EXTRA, "http://127.0.0.1:9")
        ActivityScenario.launch<MainActivity>(intent).use {
            compose.waitUntil(40_000) { anyTile() }
            tag("boardTitle").performTouchInput { longClick() }
            waitFor("caregiverBar")
            Thread.sleep(1000); compose.waitForIdle()
            if (has("checklistDismiss")) tap("checklistDismiss")
            if (has("hintDismiss")) tap("hintDismiss")
            tap("editButton"); waitFor("addFolderButton")
            addItem("addFolderButton", "Snacks")
            waitTile("Folder", "Snacks")
            addItem("addFolderButton", "Drinks")
            waitTile("Folder", "Drinks")
            tap("editButton")
            tapTile("Folder", "Snacks")
            waitFor("homeButton")
            tap("editButton"); waitFor("addWordButton")
            addItem("addWordButton", "juice")
            waitTile("Word", "juice")
            tap("editButton")
            tap("homeButton")
            waitTile("Folder", "Snacks")

            // Copy juice in Food, paste it into Drinks.
            tapTile("Folder", "Snacks")
            waitTile("Word", "juice")
            tap("editButton"); waitFor("multiSelectStart")
            if (has("hintDismiss")) tap("hintDismiss")
            tap("multiSelectStart"); waitFor("multiEditBar")
            screenshot("01-multi-edit-bar.png")
            tapTile("Word", "juice")
            tap("multiCopy")
            tap("multiSelectDone")
            tap("editButton")
            tap("homeButton")
            waitTile("Folder", "Drinks")
            tapTile("Folder", "Drinks")
            tap("editButton"); waitFor("multiSelectStart")
            tap("multiSelectStart"); waitFor("multiPaste")
            tap("multiPaste"); settle()
            tap("multiSelectDone")
            tap("editButton")
            waitTile("Word", "juice")
            screenshot("02-pasted-into-drinks.png")
            tap("homeButton")
            tapTile("Folder", "Snacks")
            assertEquals("copy keeps juice in Snacks", 1, tileCount("Word", "juice"))

            // Move juice from Snacks to Home, then undo.
            tap("editButton"); waitFor("multiSelectStart")
            tap("multiSelectStart"); waitFor("multiEditBar")
            tapTile("Word", "juice")
            tap("multiMove"); waitFor("multiMoveHome")
            screenshot("03-move-to.png")
            tap("multiMoveHome"); settle()
            compose.waitUntil(10_000) { tileCount("Word", "juice") == 0 }
            tap("multiUndo"); settle()
            waitTile("Word", "juice")
            tapTile("Word", "juice")
            tap("multiMove"); waitFor("multiMoveHome")
            tap("multiMoveHome"); settle()
            tap("multiSelectDone")
            tap("editButton")
            tap("homeButton")
            waitTile("Word", "juice")
            screenshot("04-moved-to-home.png")
        }
    }
}
