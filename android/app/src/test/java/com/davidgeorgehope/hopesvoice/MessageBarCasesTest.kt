package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.ImportedBoard
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** tests/shared/cases/message-bar.json (#1), the same data iOS EditWorkflowTests.testSharedMessageBarCases checks. */
class MessageBarCasesTest {
    private val shared = Json.parseToJsonElement(File("../../tests/shared/cases/message-bar.json").readText()).jsonObject

    private fun switches(bar: MessageBarSettings) =
        mapOf("speakOnTap" to bar.speakOnTap, "speakOnBarTap" to bar.speakOnBarTap, "clearAfterSpeak" to bar.clearAfterSpeak)

    private fun bools(o: JsonObject) = o.mapValues { it.value.jsonPrimitive.boolean }

    @Test
    fun switchTitlesAndNewProfileDefaults() = runTest {
        val titles = shared["switches"]!!.jsonArray.map { it.jsonObject["key"]!!.jsonPrimitive.content + "=" + it.jsonObject["title"]!!.jsonPrimitive.content }
        assertEquals(
            listOf(
                "speakOnTap=" + MessageBarSettings.SPEAK_ON_TAP_TITLE,
                "speakOnBarTap=" + MessageBarSettings.SPEAK_ON_BAR_TAP_TITLE,
                "clearAfterSpeak=" + MessageBarSettings.CLEAR_AFTER_SPEAK_TITLE,
            ),
            titles,
        )
        val defaults = bools(shared["defaults"]!!.jsonObject)
        assertEquals(defaults, switches(MessageBarSettings.DEFAULT))
        assertEquals(defaults, switches(ProfilePreferences.DEFAULT.messageBar))
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker())
        session.loadHome()
        assertEquals("a new profile's Settings", defaults, switches(session.state.messageBar))
    }

    @Test
    fun aChangedSwitchIsKeptAcrossARelaunch() = runTest {
        val dir = Files.createTempDirectory("hv-bar").toFile()
        val file = File(dir, "prefs.json")
        val first = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker(), preferences = FileProfilePreferencesStore(file))
        first.loadHome()
        first.setMessageBar(first.state.messageBar.copy(clearAfterSpeak = false, speakOnBarTap = false))
        val again = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker(), preferences = FileProfilePreferencesStore(file))
        again.loadHome()
        assertEquals(mapOf("speakOnTap" to true, "speakOnBarTap" to false, "clearAfterSpeak" to false), switches(again.state.messageBar))
        dir.deleteRecursively()
    }

    @Test
    fun importCases() {
        val base = Json.parseToJsonElement(File("../../tests/shared/fixtures/folders.bestwishes.json").readText()).jsonObject
        for (c in shared["import"]!!.jsonArray.map { it.jsonObject }) {
            val id = c["id"]!!.jsonPrimitive.content
            val profile = base["profile"]!!.jsonObject
            val bar = (profile["messageBar"] as? JsonObject).orEmpty()
                .filterKeys { it !in setOf("speakOnTap", "speakOnBarTap", "clearAfterSpeak") } + c["messageBar"]!!.jsonObject
            val doc = JsonObject(base + ("profile" to JsonObject(profile + ("messageBar" to JsonObject(bar)))))
            val imported = BoardImport.decodeAndValidate(doc.toString())
            assertEquals(id, bools(c["expect"]!!.jsonObject), switches(ImportedBoard.messageBar(imported.profile)))
        }
    }

    @Test
    fun behaviorCases() = runTest {
        for (c in shared["behavior"]!!.jsonArray.map { it.jsonObject }) {
            val id = c["id"]!!.jsonPrimitive.content
            var bar = MessageBarSettings.DEFAULT
            for ((key, value) in bools(c["settings"]!!.jsonObject)) {
                bar = when (key) {
                    "speakOnTap" -> bar.copy(speakOnTap = value)
                    "speakOnBarTap" -> bar.copy(speakOnBarTap = value)
                    "clearAfterSpeak" -> bar.copy(clearAfterSpeak = value)
                    else -> { fail("unknown switch $key in $id"); bar }
                }
            }
            val speaker = RecordingSpeaker()
            val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker, settings = bar)
            session.loadHome()
            val words = mutableListOf<String>()
            val sentences = mutableListOf<String>()
            for (step in c["steps"]!!.jsonArray.map { it.jsonPrimitive.content }) {
                val before = speaker.spoken.size
                when {
                    step.startsWith("tap:") -> {
                        val word = step.removePrefix("tap:")
                        session.tapWord((session.state.items.first { it is BoardItem.Word && it.displayName == word } as BoardItem.Word).card)
                        words += speaker.spoken.drop(before)
                    }
                    step == "tap_bar" -> { session.tapBar(); sentences += speaker.spoken.drop(before) }
                    step == "speak" -> { session.speakBar(); sentences += speaker.spoken.drop(before) }
                    else -> fail("unknown step $step in $id")
                }
            }
            val expect = c["expect"]!!.jsonObject
            fun list(k: String) = expect[k]!!.jsonArray.map { it.jsonPrimitive.content }
            assertEquals("$id words", list("words"), words)
            assertEquals("$id sentences", list("sentences"), sentences)
            assertEquals("$id strip", list("strip"), session.state.strip.chips.map { it.spokenText })
        }
    }
}
