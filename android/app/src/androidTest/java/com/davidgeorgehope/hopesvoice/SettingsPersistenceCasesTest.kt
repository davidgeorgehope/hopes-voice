package com.davidgeorgehope.hopesvoice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.caregiver.ProfileStore
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.VoiceSettings
import com.davidgeorgehope.hopesvoice.data.WordClass
import com.davidgeorgehope.hopesvoice.data.WordTypeColors
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * tests/shared/cases/settings-persistence.json on a device or emulator (#1): caregiver settings changed per
 * profile survive a relaunch. The JVM test test/SettingsPersistenceCasesTest runs the same cases.
 */
@RunWith(AndroidJUnit4::class)
class SettingsPersistenceCasesTest {
    @Test
    fun sharedSettingsPersistenceCases() = runBlocking {
        val text = InstrumentationRegistry.getInstrumentation().context.assets.open("cases/settings-persistence.json")
            .bufferedReader(Charsets.UTF_8).use { it.readText() }
        val dir = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "hv-settings-persist")
        dir.deleteRecursively()
        dir.mkdirs()
        runSharedSettingsPersistenceCasesOnDevice(text, dir)
    }
}

suspend fun runSharedSettingsPersistenceCasesOnDevice(sharedText: String, workDir: File) {
    val shared = Json.parseToJsonElement(sharedText).jsonObject
    val cases = shared["cases"]!!.let { it as kotlinx.serialization.json.JsonArray }.map { it.jsonObject }
    assertTrue(cases.isNotEmpty())
    val profilesById = mapOf("child1" to KidProfile.CHILD1, "child2" to KidProfile.CHILD2)

    for ((index, c) in cases.withIndex()) {
        val id = c["id"]!!.jsonPrimitive.content
        val root = File(workDir, "case-$index").also { it.mkdirs() }
        val names = ProfileStore(root)
        fun prefsFile(profile: KidProfile) = File(names.directoryFor(profile), "preferences.json")
        suspend fun launch(profile: KidProfile) = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            preferences = FileProfilePreferencesStore(prefsFile(profile)),
        ).also { it.restoreLastBoard() }

        val byProfile = c["profiles"]!!.jsonObject
        for ((pid, entryEl) in byProfile.entries.sortedBy { it.key }) {
            val profile = profilesById.getValue(pid)
            val set = entryEl.jsonObject["set"]!!.jsonObject
            val session = launch(profile)
            if ("gridColumns" in set || "gridRows" in set) {
                session.setGridSize(
                    columns = set["gridColumns"]?.jsonPrimitive?.int ?: session.state.gridColumnsSetting,
                    rows = set["gridRows"]?.jsonPrimitive?.int ?: session.state.gridRowsSetting,
                )
            }
            set["background"]?.let { assertTrue("$id $pid background", session.setBoardBackground(it.jsonPrimitive.content)) }
            set["wordTypeColor"]?.jsonObject?.let { w ->
                val store = FileProfilePreferencesStore(prefsFile(profile))
                val prefs = store.read()
                val type = WordClass.fromImportName(w["type"]!!.jsonPrimitive.content)!!
                store.write(prefs.copy(colors = prefs.colors.copy(colors = WordTypeColors.setting(w["hex"]!!.jsonPrimitive.content, type, prefs.colors.colors))))
            }
            if ("voiceRate" in set || "voicePitch" in set) {
                val voice = FileProfilePreferencesStore(prefsFile(profile)).read().voice
                session.setVoice(
                    VoiceSettings(
                        voice.voiceId,
                        set["voiceRate"]?.jsonPrimitive?.double ?: voice.rate,
                        set["voicePitch"]?.jsonPrimitive?.double ?: voice.pitch,
                    ),
                )
            }
            set["messageBar"]?.jsonObject?.let { m ->
                val bar = session.state.messageBar
                session.setMessageBar(
                    bar.copy(
                        speakOnTap = m["speakOnTap"]?.jsonPrimitive?.boolean ?: bar.speakOnTap,
                        speakOnBarTap = m["speakOnBarTap"]?.jsonPrimitive?.boolean ?: bar.speakOnBarTap,
                        clearAfterSpeak = m["clearAfterSpeak"]?.jsonPrimitive?.boolean ?: bar.clearAfterSpeak,
                    ),
                )
            }
            set["displayName"]?.let { names.setDisplayName(it.jsonPrimitive.content, profile) }
        }

        // Relaunch: fresh stores over the same saved files.
        val againNames = ProfileStore(root)
        for ((pid, entryEl) in byProfile.entries.sortedBy { it.key }) {
            val profile = profilesById.getValue(pid)
            val again = launch(profile)
            val saved = FileProfilePreferencesStore(prefsFile(profile)).read()
            val expect: JsonObject = entryEl.jsonObject["expect"]!!.jsonObject
            val tag = "$id $pid"
            for ((key, want) in expect) {
                when (key) {
                    "gridColumns" -> assertEquals("$tag gridColumns", want.jsonPrimitive.int, again.state.gridColumnsSetting)
                    "gridRows" -> assertEquals("$tag gridRows", want.jsonPrimitive.int, again.state.gridRowsSetting)
                    "background" -> assertEquals("$tag background", want.jsonPrimitive.content, again.state.boardBackgroundHex)
                    "wordTypeColor", "wordTypeStandard" -> {
                        val w = want.jsonObject
                        val type = WordClass.fromImportName(w["type"]!!.jsonPrimitive.content)!!
                        assertEquals("$tag $key", w["hex"]!!.jsonPrimitive.content, WordTypeColors.hex(type, saved.colors.colors))
                    }
                    "voiceRate" -> assertEquals("$tag voiceRate", want.jsonPrimitive.double, again.state.voice.rate, 1e-9)
                    "voicePitch" -> assertEquals("$tag voicePitch", want.jsonPrimitive.double, again.state.voice.pitch, 1e-9)
                    "messageBar" -> {
                        val m = want.jsonObject
                        val bar = again.state.messageBar
                        assertEquals("$tag speakOnTap", m["speakOnTap"]!!.jsonPrimitive.boolean, bar.speakOnTap)
                        assertEquals("$tag speakOnBarTap", m["speakOnBarTap"]!!.jsonPrimitive.boolean, bar.speakOnBarTap)
                        assertEquals("$tag clearAfterSpeak", m["clearAfterSpeak"]!!.jsonPrimitive.boolean, bar.clearAfterSpeak)
                    }
                    "displayName" -> assertEquals("$tag displayName", want.jsonPrimitive.content, againNames.displayName(profile))
                    else -> fail("unknown expect key $key in $tag")
                }
            }
        }
    }
    workDir.deleteRecursively()
}
