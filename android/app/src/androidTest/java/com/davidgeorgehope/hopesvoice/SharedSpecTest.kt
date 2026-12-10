package com.davidgeorgehope.hopesvoice

import android.content.Intent
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.davidgeorgehope.hopesvoice.diag.LaunchHooks
import com.davidgeorgehope.hopesvoice.diag.SpeakTrace
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Runs tests/shared/behavior-spec.json, the platform-neutral behavior spec that the iOS SharedSpecUITests also runs,
 * and writes what it saw. tests/shared/check.py judges the result against the spec and the speak log; this test
 * itself only fails when it cannot run. Run it with tests/shared/run.sh android.
 */
@RunWith(AndroidJUnit4::class)
class SharedSpecTest {
    @get:Rule
    val compose: ComposeTestRule = createEmptyComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val target = instrumentation.targetContext
    private val out: File by lazy { target.getExternalFilesDir(null) ?: target.filesDir }
    private var scenario: ActivityScenario<MainActivity>? = null

    @Test
    fun sharedBehaviorSpec() {
        val spec = JSONObject(asset("behavior-spec.json"))
        val only = InstrumentationRegistry.getArguments().getString("scenario")
        File(out, "speak.log").delete()
        File(out, "shared-spec").deleteRecursively()
        File(out, "shared-spec").mkdirs()
        SpeakTrace.file = File(out, "speak.log")
        val scenarios = spec.getJSONArray("scenarios")
        for (i in 0 until scenarios.length()) {
            val s = scenarios.getJSONObject(i)
            if (only != null && s.getString("id") != only) continue
            val observed = runScenario(s)
            File(out, "shared-spec/${s.getString("id")}.json").writeText(observed.toString(1))
        }
    }

    private fun asset(path: String): String =
        instrumentation.context.assets.open(path).bufferedReader(Charsets.UTF_8).use { it.readText() }

    private fun runScenario(s: JSONObject): JSONObject {
        val id = s.getString("id")
        resetApp()
        SpeakTrace.log("spec-scenario $id")
        val steps = JSONArray()
        val list = s.getJSONArray("steps")
        for (i in 0 until list.length()) {
            val step = list.getJSONObject(i)
            val record = JSONObject().put("id", step.getString("id"))
            try {
                act(step)
            } catch (error: Throwable) {
                record.put("error", (error.message ?: error.toString()).lineSequence().first().take(300))
            }
            pause(step.optDouble("wait", 1.6))
            observe(step.optJSONObject("expect"), record)
            steps.put(record)
        }
        scenario?.close()
        scenario = null
        // Layout differs by screen size, so a known gap can be limited to one form (known-gaps.json "form").
        val form = if (target.resources.configuration.smallestScreenWidthDp >= 600) "tablet" else "phone"
        return JSONObject().put("platform", "android").put("form", form).put("scenario", id).put("steps", steps)
    }

    /** A brand-new install: no saved boards, profiles, settings or pictures. */
    private fun resetApp() {
        scenario?.close()
        scenario = null
        target.filesDir.listFiles()?.forEach { it.deleteRecursively() }
        target.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
    }

    private fun launch(importPath: String?, starter: String? = null, notReady: String? = null) {
        scenario?.close()
        val intent = Intent(target, MainActivity::class.java)
            // Offline, like the iOS default install: nothing answers here, so the app uses what is on the device.
            .putExtra(MainActivity.API_BASE_URL_EXTRA, "http://127.0.0.1:9")
        if (importPath != null) {
            val dest = File(target.cacheDir, "shared-spec/" + importPath.substringAfterLast('/'))
            dest.parentFile?.mkdirs()
            dest.writeText(asset(importPath))
            intent.putExtra(LaunchHooks.IMPORT_BOARD, dest.absolutePath)
        }
        // A starter preset (#172), as the iOS -StarterBoard / -NotReady launch arguments.
        if (starter != null) intent.putExtra(LaunchHooks.STARTER_BOARD, starter)
        if (notReady != null) intent.putExtra(LaunchHooks.NOT_READY, notReady)
        scenario = ActivityScenario.launch(intent)
        compose.waitUntil(40_000) { tiles().isNotEmpty() }
    }

    private fun act(step: JSONObject) {
        when (val action = step.getString("action")) {
            "launch" -> {
                val import = step.optString("import").takeIf { it.isNotEmpty() }
                launch(import, step.optString("starter").ifEmpty { null }, step.optString("not_ready").ifEmpty { null })
                if (import != null) {
                    // The import runs in the background; wait for its first folder, at most the spec's settle time.
                    val first = step.optString("ready_label").takeIf { it.isNotEmpty() }
                    if (first != null) compose.waitUntil((step.optDouble("settle", 25.0) * 1000).toLong()) { findTile(first) != null }
                } else {
                    pause(step.optDouble("settle", 3.0))
                }
            }
            "relaunch" -> {
                launch(null)
                pause(3.0)
            }
            "tap_word" -> tapTile("Word", step.getString("label"))
            "tap_folder" -> tapTile("Folder", step.getString("label"))
            "back" -> tapTag("backButton")
            "home" -> tapTag("homeButton")
            "speak" -> tapTag("speakButton")
            // The message bar itself: on the default compact bar a tap speaks the sentence.
            "tap_bar" -> tapTag("messageBar")
            "backspace" -> tapTag("backspaceButton")
            "clear" -> tapTag("clearButton")
            else -> error("unknown action $action")
        }
    }

    private fun pause(seconds: Double) {
        Thread.sleep((seconds * 1000).toLong())
        compose.waitForIdle()
    }

    private fun tiles(): List<SemanticsNode> =
        compose.onAllNodes(SemanticsMatcher("board tile") { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("tile-") == true })
            .fetchSemanticsNodes(atLeastOneRootRequired = false)

    private fun tileMatcher(kind: String?, label: String) = SemanticsMatcher("$kind tile $label") { node ->
        val tag = node.config.getOrNull(SemanticsProperties.TestTag) ?: return@SemanticsMatcher false
        val desc = node.config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ").orEmpty()
        // A dimmed coming-soon button (#172) is still on the board; its description says so after the label.
        val name = desc.removeSuffix(", coming soon")
        tag.startsWith("tile-") && (if (kind == null) name == "Word $label" || name == "Folder $label" else name == "$kind $label")
    }

    private fun findTile(label: String, kind: String? = null): SemanticsNode? =
        tiles().firstOrNull { tileMatcher(kind, label).matches(it) }

    private fun tapTile(kind: String, label: String) {
        val matcher = tileMatcher(kind, label)
        if (compose.onAllNodes(matcher).fetchSemanticsNodes(atLeastOneRootRequired = false).isEmpty()) {
            compose.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(matcher)
        }
        compose.onAllNodes(matcher).onFirst().performTouchInput { click() }
    }

    private fun tapTag(tag: String) {
        val matcher = SemanticsMatcher("tag $tag") { it.config.getOrNull(SemanticsProperties.TestTag) == tag }
        val nodes = compose.onAllNodes(matcher).fetchSemanticsNodes(atLeastOneRootRequired = false)
        if (nodes.isEmpty()) error("missing $tag")
        compose.onAllNodes(matcher).onFirst().performTouchInput { click() }
    }

    private fun observe(expect: JSONObject?, record: JSONObject) {
        val chips = compose.onAllNodes(SemanticsMatcher("strip chip") { it.config.getOrNull(SemanticsProperties.TestTag)?.startsWith("chip-") == true })
            .fetchSemanticsNodes(atLeastOneRootRequired = false)
            .sortedBy { it.boundsInRoot.left }
            .map { node -> node.config.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text }.orEmpty() }
        record.put("strip", JSONArray(chips))
        val seen = JSONObject()
        for (key in listOf("visible", "absent")) {
            val labels = expect?.optJSONArray(key) ?: continue
            for (i in 0 until labels.length()) {
                val label = labels.getString(i)
                seen.put(label, findTile(label) != null)
            }
        }
        record.put("tiles", seen)
    }

}
