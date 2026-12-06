package com.davidgeorgehope.hopesvoice

import android.content.Intent
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Drives the caregiver tools added for #167, #168 and #169 on a real screen: multi-edit, the button editor, board look. */
@RunWith(AndroidJUnit4::class)
class CaregiverToolsSmokeTest {
    @get:Rule
    val compose: ComposeTestRule = createEmptyComposeRule()
    private val target = InstrumentationRegistry.getInstrumentation().targetContext

    private fun tag(t: String) = compose.onAllNodes(hasTestTag(t)).onFirst()
    private fun has(t: String) = compose.onAllNodes(hasTestTag(t)).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()
    /** Scrolls every vertical list that holds [t] until it is on screen. */
    private fun reveal(t: String) {
        val lists = compose.onAllNodes(androidx.compose.ui.test.hasScrollAction() and androidx.compose.ui.test.hasAnyDescendant(hasTestTag(t)))
        val n = lists.fetchSemanticsNodes(atLeastOneRootRequired = false).size
        android.util.Log.i("HVSMOKE", "reveal $t lists=$n")
        for (i in 0 until n) runCatching { lists[i].performScrollToNode(hasTestTag(t)) }.onFailure { android.util.Log.i("HVSMOKE", "reveal fail ${it.message?.lineSequence()?.take(3)?.joinToString(" | ")}") }
        compose.waitForIdle()
        // Fallback: swipe the open sheet up until the node is really on screen.
        var tries = 0
        while (has(t) && tag(t).fetchSemanticsNode().boundsInRoot.height <= 1f && tries++ < 10) {
            val sheet = listOf("settingsSheet", "buttonEditor").firstOrNull { has(it) } ?: break
            tag(sheet).performTouchInput { swipeUp(startY = bottom * 0.8f, endY = bottom * 0.45f) }
            compose.waitForIdle()
        }
    }
    private fun tap(t: String) { reveal(t); android.util.Log.i("HVSMOKE", "tap $t"); if (!has(t)) { dumped = false; dumpTags() }; tag(t).performScrollToIfPossible().performTouchInput { click() }; compose.waitForIdle() }
    private fun waitFor(t: String) = compose.waitUntil(10_000) { has(t) }
    private val tileMatcher = SemanticsMatcher("tile") { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("tile-") == true }
    private fun tiles() = compose.onAllNodes(tileMatcher).fetchSemanticsNodes(atLeastOneRootRequired = false)

    private fun androidx.compose.ui.test.SemanticsNodeInteraction.performScrollToIfPossible() =
        try { performScrollTo() } catch (e: Throwable) { android.util.Log.i("HVSMOKE", "no scroll: ${e.message?.lineSequence()?.first()}"); this }

    private var dumped = false
    private fun dumpTags() {
        if (dumped) return
        dumped = true
        val tags = compose.onAllNodes(SemanticsMatcher("any") { it.config.getOrNull(SemanticsProperties.TestTag) != null }, useUnmergedTree = true)
            .fetchSemanticsNodes(atLeastOneRootRequired = false).mapNotNull { it.config.getOrNull(SemanticsProperties.TestTag) }
        android.util.Log.i("HVSMOKE", tags.joinToString(","))
    }

    @Test
    fun caregiverToolsWork() {
        target.filesDir.listFiles()?.forEach { it.deleteRecursively() }
        target.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
        val intent = Intent(target, MainActivity::class.java).putExtra(MainActivity.API_BASE_URL_EXTRA, "http://127.0.0.1:9")
        ActivityScenario.launch<MainActivity>(intent).use {
            compose.waitUntil(40_000) { tiles().isNotEmpty() }
            assertTrue("a new profile has the solid blue bar, as on iOS", has("messageBar") && !has("speakButton"))
            tag("boardTitle").performTouchInput { longClick() }
            waitFor("caregiverBar")
            Thread.sleep(1000); compose.waitForIdle()
            if (has("checklistDismiss")) tap("checklistDismiss")
            tap("editButton")
            compose.waitUntil(10_000) { has("addWordButton") || run { dumpTags(); false } }

            // Multi-edit (#168)
            tap("multiSelectStart")
            waitFor("multiEditBar")
            val firstTile = tiles().first().config[SemanticsProperties.TestTag]
            tap(firstTile)
            val count = tag("multiSelectedCount").fetchSemanticsNode().config.getOrNull(SemanticsProperties.Text)?.joinToString { it.text }
            assertEquals("1 selected", count)
            tap("multiColor"); waitFor("multiColor-E06666"); tap("multiColor-E06666")
            tap("multiHide")
            Thread.sleep(1500); compose.waitForIdle()
            tap("multiUndo")
            Thread.sleep(1500); compose.waitForIdle()
            tap("multiSelectDone")
            assertTrue(!has("multiEditBar"))

            // Button editor (#167)
            tap(tiles().first().config[SemanticsProperties.TestTag])
            waitFor("buttonEditor")
            tag("editorChoosePhoto").performScrollTo().assertIsDisplayed()
            tag("editorTakePhoto").assertIsDisplayed()
            tap("editorFindPicture"); waitFor("pictureSearchField")
            tap("editorColor-6FA8DC")
            tag("editorSave").performScrollTo().assertIsDisplayed()
            tap("editorCancel")
            tap("editButton")

            // Board look (#169)
            tap("settingsButton"); waitFor("settingsSheet")
            tap("settingsBackground-000000")
            assertTrue("settings stays open after picking a background", has("settingsSheet"))
            tap("settingsMessageBarStyle-standard")
            tag("closeSettingsButton").assertIsDisplayed()
            tap("closeSettingsButton")
            compose.waitUntil(5_000) { !has("settingsSheet") }
            assertTrue("the standard bar has Speak", has("speakButton"))
            assertTrue(has("messageBar"))
        }
    }
}
