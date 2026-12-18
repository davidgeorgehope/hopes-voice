package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.InstallIdentity
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.StarterPack
import com.davidgeorgehope.hopesvoice.data.VoiceSettings
import com.davidgeorgehope.hopesvoice.speech.AndroidTtsSpeaker
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * tests/shared/cases/pronoun-i.json (#136): a lone pronoun "I" is sent to the speech engine as "eye"
 * while the tile and message bar still show "I", and sentences containing "I" are left unchanged.
 * Also runs against the real AndroidTtsSpeaker on an emulator in androidTest/PronounICasesTest.
 */
class PronounICasesTest {
    private fun sharedText(): String = File("../../tests/shared/cases/pronoun-i.json").readText()

    private fun seededStarterDir(): File {
        val dir = Files.createTempDirectory("hv-pronoun-i-").toFile()
        val pack = File("src/main/assets/starter")
        assertTrue(
            StarterPack.seedIfNew(
                InstallIdentity("a".repeat(20), InstallIdentity.Seed.STARTER),
                AssetStore(dir),
                MemoryImportedBoardStore(),
            ) { name -> File(pack, name).takeIf { it.isFile }?.inputStream() },
        )
        return dir
    }

    private fun offlineSession(dir: File, speaker: RecordingSpeaker, prefs: MemoryProfilePreferencesStore): BoardSession {
        val store = AssetStore(dir)
        val repo = FallbackBoardRepository(ApiBoardRepository(baseUrl = "http://127.0.0.1:1"), BundledFixtures.repository(), store)
        return BoardSession(
            repository = repo,
            speaker = speaker,
            overlays = MemoryBoardOverlayStore(),
            preferences = prefs,
            assetStore = store,
        )
    }

    @Test
    fun sharedPronounICases() = runTest {
        val shared = Json.parseToJsonElement(sharedText()).jsonObject
        val substitute = shared["substitute"]!!.jsonPrimitive.content
        assertEquals(AndroidTtsSpeaker.SPOKEN_PRONOUN_I, substitute)

        val utterances = shared["utterances"]!!.jsonArray.map { it.jsonObject }
        assertTrue(utterances.isNotEmpty())
        for (u in utterances) {
            val input = u["input"]!!.jsonPrimitive.content
            val expected = u["expected"]!!.jsonPrimitive.content
            val isLone = u["is_lone_pronoun_i"]!!.jsonPrimitive.boolean
            val why = u["why"]!!.jsonPrimitive.content
            assertEquals("isLonePronounI($input) [$why]", isLone, AndroidTtsSpeaker.isLonePronounI(input))
            assertEquals("spokenText($input) [$why]", expected, AndroidTtsSpeaker.spokenText(input))
        }

        val dir = seededStarterDir()
        try {
            val scenarios = shared["strip_scenarios"]!!.jsonArray.map { it.jsonObject }
            assertTrue(scenarios.isNotEmpty())
            for (s in scenarios) {
                val name = s["name"]!!.jsonPrimitive.content
                val words = s["words"]!!.jsonArray.map { it.jsonPrimitive.content }
                val deviceVoice = s["device_voice"]!!.jsonPrimitive.boolean
                val expectedDisplay = s["expected_display"]!!.jsonArray.map { it.jsonPrimitive.content }
                val expectedUtterances = s["expected_utterances"]!!.jsonArray.map { it.jsonPrimitive.content }
                val expectedClips = s["expected_clips"]!!.jsonArray.map { it.jsonPrimitive.content }

                val speaker = RecordingSpeaker()
                val prefs = MemoryProfilePreferencesStore(
                    ProfilePreferences(
                        voice = VoiceSettings(buttonsUseDeviceVoice = deviceVoice),
                        messageBar = MessageBarSettings(speakOnTap = false, clearAfterSpeak = false),
                    ),
                )
                val session = offlineSession(dir, speaker, prefs)
                session.loadHome()
                for (w in words) {
                    val card = session.state.items.filterIsInstance<BoardItem.Word>().firstOrNull { it.card.word == w }
                    if (card != null) session.tap(card) else session.addPhraseToMessageBar(w)
                }
                assertEquals("display labels [$name]", expectedDisplay, session.state.strip.chips.map { it.spokenText })

                speaker.spoken.clear()
                speaker.events.clear()
                session.speakBar()

                val actualClips = speaker.events.filter { it.clip }.map { it.text }
                val actualUtterances = speaker.events.filter { !it.clip && !it.recording }
                    .map { AndroidTtsSpeaker.spokenText(it.text) }
                assertEquals("clips [$name]", expectedClips, actualClips)
                assertEquals("utterances [$name]", expectedUtterances, actualUtterances)
            }

            // Tile tap on "I" skips bundled i.mp3 and routes through TTS as "eye".
            val tapSpeaker = RecordingSpeaker()
            val tapSession = offlineSession(dir, tapSpeaker, MemoryProfilePreferencesStore())
            tapSession.loadHome()
            val iCard = tapSession.state.items.filterIsInstance<BoardItem.Word>().first { it.card.word == "I" }
            tapSession.tap(iCard)
            assertEquals(listOf("I"), tapSession.state.strip.chips.map { it.spokenText })
            assertEquals(1, tapSpeaker.events.size)
            assertFalse("bundled i.mp3 must be skipped", tapSpeaker.events.single().clip)
            assertEquals("eye", AndroidTtsSpeaker.spokenText(tapSpeaker.events.single().text))
        } finally {
            dir.deleteRecursively()
        }
    }
}
