package com.davidgeorgehope.hopesvoice

import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * #199: Done on the Settings, Help and History sheets sits fully above the navigation bar and closes its sheet.
 * #201: on the default dark board those sheets are dark, not white.
 */
@RunWith(AndroidJUnit4::class)
class SheetDoneAndLookTest {
    @get:Rule
    val compose: ComposeTestRule = createEmptyComposeRule()
    private val target = InstrumentationRegistry.getInstrumentation().targetContext

    private fun tag(t: String) = compose.onAllNodes(hasTestTag(t), useUnmergedTree = true).onFirst()
    private fun has(t: String) = compose.onAllNodes(hasTestTag(t), useUnmergedTree = true).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty()
    private fun tap(t: String) {
        runCatching { tag(t).performScrollTo() }
        compose.waitForIdle()
        tag(t).performTouchInput { click() }
        compose.waitForIdle()
    }
    private val tileMatcher = SemanticsMatcher("tile") { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("tile-") == true }

    private fun shot(name: String): Bitmap {
        Thread.sleep(600)
        val bmp = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        val dir = File(target.getExternalFilesDir(null), "sheet-shots")
        dir.mkdirs()
        File(dir, name + ".png").outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return bmp
    }

    private fun luminance(bmp: Bitmap, x: Int, y: Int): Double {
        val c = bmp.getPixel(x.coerceIn(0, bmp.width - 1), y.coerceIn(0, bmp.height - 1))
        return (0.2126 * ((c shr 16) and 0xFF) + 0.7152 * ((c shr 8) and 0xFF) + 0.0722 * (c and 0xFF)) / 255.0
    }

    @Test
    fun doneClosesSheetsAboveNavBarAndSheetsAreDark() {
        target.filesDir.listFiles()?.forEach { it.deleteRecursively() }
        target.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
        val intent = Intent(target, MainActivity::class.java).putExtra(MainActivity.API_BASE_URL_EXTRA, "http://127.0.0.1:9")
        val failures = mutableListOf<String>()
        ActivityScenario.launch<MainActivity>(intent).use { scenario ->
            compose.waitUntil(40_000) { compose.onAllNodes(tileMatcher).fetchSemanticsNodes(atLeastOneRootRequired = false).isNotEmpty() }
            var navBottom = 0
            var screenHeight = 0
            scenario.onActivity { a ->
                val root = a.window.decorView
                navBottom = ViewCompat.getRootWindowInsets(root)?.getInsets(WindowInsetsCompat.Type.navigationBars() or WindowInsetsCompat.Type.systemGestures())?.bottom ?: 0
                screenHeight = root.height
            }

            fun checkSheet(sheet: String, close: String) {
                compose.waitUntil(10_000) { has(sheet) }
                val bmp = shot(sheet + "-open")
                // Sample the sheet card near its left edge, level with the Done button, away from text.
                val sheetBounds = tag(sheet).fetchSemanticsNode().boundsInWindow
                val done = tag(close).fetchSemanticsNode().boundsInWindow
                val lum = luminance(bmp, (sheetBounds.left + 6).toInt(), done.center.y.toInt())
                if (done.bottom > screenHeight - navBottom + 1) failures += sheet + ": Done bottom " + done.bottom + " is under the navigation bar (top " + (screenHeight - navBottom) + ")"
                if (lum > 0.5) failures += sheet + ": sheet background is light (luminance " + lum + ") on the dark board"
                tap(close)
                val closed = runCatching { compose.waitUntil(5_000) { !has(sheet) } }.isSuccess
                shot(sheet + "-after-done")
                if (!closed) failures += sheet + ": still open after tapping Done"
            }

            // History (kid mode header)
            tap("kidHistoryButton")
            checkSheet("historySheet", "closeHistoryButton")

            // Caregiver mode: Settings, then Help from Settings
            tag("boardTitle").performTouchInput { longClick() }
            compose.waitUntil(10_000) { has("caregiverBar") }
            Thread.sleep(1000); compose.waitForIdle()
            if (has("checklistDismiss")) tap("checklistDismiss")
            tap("settingsButton")
            checkSheet("settingsSheet", "closeSettingsButton")
            tap("helpButton")
            checkSheet("helpSheet", "closeHelpButton")
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }
}
