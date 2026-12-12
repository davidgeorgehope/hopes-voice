package com.davidgeorgehope.hopesvoice

import android.content.Intent
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * tests/shared/cases/message-bar.json on a device or emulator (#1): Settings shows the three message-bar
 * switches with the iOS titles and a new profile's values, and a switch a caregiver turns off stays off and is saved for the next launch.
 */
@RunWith(AndroidJUnit4::class)
class MessageBarSettingsUiTest {
    @get:Rule
    val compose: ComposeTestRule = createEmptyComposeRule()
    private val target = InstrumentationRegistry.getInstrumentation().targetContext
    private val shared = Json.parseToJsonElement(
        InstrumentationRegistry.getInstrumentation().context.assets.open("cases/message-bar.json").bufferedReader(Charsets.UTF_8).use { it.readText() },
    ).jsonObject

    /** The laid-out node with this tag; after a relaunch the closed activity's nodes can linger with empty bounds. */
    private fun tag(t: String): androidx.compose.ui.test.SemanticsNodeInteraction {
        val all = compose.onAllNodes(hasTestTag(t))
        val nodes = all.fetchSemanticsNodes(atLeastOneRootRequired = false)
        val i = nodes.indexOfFirst { it.boundsInRoot.width > 0f }
        return if (i >= 0) all[i] else all.onFirst()
    }
    private fun has(t: String) = compose.onAllNodes(hasTestTag(t)).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()
    private fun waitFor(t: String) = compose.waitUntil(15_000) { has(t) }

    /** Scrolls the open Settings sheet until [t] is on screen. */
    private fun reveal(t: String) {
        val lists = compose.onAllNodes(androidx.compose.ui.test.hasScrollAction() and androidx.compose.ui.test.hasAnyDescendant(hasTestTag(t)))
        for (i in 0 until lists.fetchSemanticsNodes(atLeastOneRootRequired = false).size) runCatching { lists[i].performScrollToNode(hasTestTag(t)) }
        compose.waitForIdle()
        var tries = 0
        while (has(t) && tag(t).fetchSemanticsNode().boundsInRoot.height <= 1f && tries++ < 10) {
            tag("settingsSheet").performTouchInput { swipeUp(startY = bottom * 0.8f, endY = bottom * 0.45f) }
            compose.waitForIdle()
        }
    }

    private fun tap(t: String) { reveal(t); tag(t).performTouchInput { click() }; compose.waitForIdle() }

    private fun state(t: String): String? { reveal(t); return tag(t).fetchSemanticsNode().config.getOrNull(SemanticsProperties.StateDescription) }

    private fun openSettings() {
        val tile = androidx.compose.ui.test.SemanticsMatcher("tile") { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("tile-") == true }
        compose.waitUntil(40_000) { compose.onAllNodes(tile).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty() }
        Thread.sleep(1000); compose.waitForIdle()
        var tries = 0
        while (!has("caregiverBar") && tries++ < 3) {
            tag("boardTitle").performTouchInput { longClick() }
            runCatching { compose.waitUntil(5_000) { has("caregiverBar") } }
        }
        waitFor("caregiverBar")
        Thread.sleep(1000); compose.waitForIdle()
        if (has("checklistDismiss")) tap("checklistDismiss")
        // A help hint can sit over the lower screen on a later launch; put it away so taps reach Settings.
        if (has("hintDismiss")) { tag("hintDismiss").performTouchInput { click() }; compose.waitForIdle() }
        tap("settingsButton")
        waitFor("settingsSheet")
    }

    /** The Settings sheet at the message-bar switches, kept in the app's external files for the PR proof (synthetic board). */
    private fun proofScreenshot() {
        compose.waitForIdle()
        val shot = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot() ?: return
        val dir = target.getExternalFilesDir(null) ?: return
        java.io.File(dir, "message-bar-settings.png").outputStream().use { shot.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test
    fun switchesShowTheSharedTitlesAndSaveAChange() {
        target.filesDir.listFiles()?.forEach { it.deleteRecursively() }
        target.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
        val switches = shared["switches"]!!.jsonArray.map { it.jsonObject["key"]!!.jsonPrimitive.content to it.jsonObject["title"]!!.jsonPrimitive.content }
        val defaults = shared["defaults"]!!.jsonObject.mapValues { it.value.jsonPrimitive.boolean }
        val intent = Intent(target, MainActivity::class.java).putExtra(MainActivity.API_BASE_URL_EXTRA, "http://127.0.0.1:9")
        ActivityScenario.launch<MainActivity>(intent).use {
            openSettings()
            for ((key, title) in switches) {
                assertEquals("$key on a new profile", if (defaults[key] == true) "On" else "Off", state(key))
                assertTrue("$title is shown", compose.onAllNodes(hasText(title)).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty())
            }
            reveal("settingsMessageBarStyle-standard")
            proofScreenshot()
            tap("clearAfterSpeak")
            assertEquals("Off", state("clearAfterSpeak"))
            tap("closeSettingsButton")
            compose.waitUntil(5_000) { !has("settingsSheet") }
            tap("settingsButton")
            waitFor("settingsSheet")
            assertEquals("still off when Settings opens again", "Off", state("clearAfterSpeak"))
            assertEquals("On", state("speakOnTap"))
            assertEquals("On", state("speakOnBarTap"))
            tap("closeSettingsButton")
        }
        // The app is closed: what the next launch reads is on disk.
        val saved = target.filesDir.walk().filter { it.name == "preferences.json" }
            .map { com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore(it).read().messageBar }.toList()
        assertTrue("a saved profile", saved.isNotEmpty())
        for (bar in saved) {
            assertEquals("kept for the next launch", com.davidgeorgehope.hopesvoice.data.MessageBarSettings.DEFAULT.copy(clearAfterSpeak = false), bar)
        }
    }
}
