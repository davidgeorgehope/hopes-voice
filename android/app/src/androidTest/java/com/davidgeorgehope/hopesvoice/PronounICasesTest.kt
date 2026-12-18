package com.davidgeorgehope.hopesvoice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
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
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * tests/shared/cases/pronoun-i.json on an Android emulator (#136): exercises the real
 * AndroidTtsSpeaker and BoardSession to confirm a lone "I" reaches TextToSpeech as "eye" on
 * tile tap, message bar, and typed speech while displaying "I", and sentences stay unchanged.
 */
@RunWith(AndroidJUnit4::class)
class PronounICasesTest {
    @Test
    fun sharedPronounICasesOnDevice() = runBlocking {
        val text = InstrumentationRegistry.getInstrumentation().context.assets.open("cases/pronoun-i.json")
            .bufferedReader(Charsets.UTF_8).use { it.readText() }
        val shared = Json.parseToJsonElement(text).jsonObject
        val appContext = InstrumentationRegistry.getInstrumentation().targetContext
        val speaker = AndroidTtsSpeaker(appContext)
        val cacheDir = File(appContext.cacheDir, "hv-pronoun-i-test").apply {
            deleteRecursively()
            mkdirs()
        }
        try {
            val store = AssetStore(cacheDir)
            assertTrue(
                StarterPack.seedIfNew(
                    InstallIdentity("a".repeat(20), InstallIdentity.Seed.STARTER),
                    store,
                    MemoryImportedBoardStore(),
                ) { name -> runCatching { appContext.assets.open("starter/$name") }.getOrNull() },
            )
            val repo = FallbackBoardRepository(ApiBoardRepository(baseUrl = "http://127.0.0.1:1"), BundledFixtures.repository(), store)

            // 1. Every shared utterance case through the real AndroidTtsSpeaker.
            val utterances = shared["utterances"]!!.jsonArray.map { it.jsonObject }
            assertTrue(utterances.isNotEmpty())
            for (u in utterances) {
                val input = u["input"]!!.jsonPrimitive.content
                val expected = u["expected"]!!.jsonPrimitive.content
                val isLone = u["is_lone_pronoun_i"]!!.jsonPrimitive.boolean
                assertEquals(isLone, AndroidTtsSpeaker.isLonePronounI(input))
                speaker.speak(input, volume = 0f, flush = true)
                assertEquals("real AndroidTtsSpeaker($input)", expected, speaker.lastUtteranceSpeechString)
            }

            // 2. Tile tap on "I" with seeded starter clips (including i.mp3).
            val session = BoardSession(
                repository = repo,
                speaker = speaker,
                overlays = MemoryBoardOverlayStore(),
                preferences = MemoryProfilePreferencesStore(
                    ProfilePreferences(
                        voice = VoiceSettings(buttonsUseDeviceVoice = false),
                        messageBar = MessageBarSettings(speakOnTap = true, clearAfterSpeak = false),
                    ),
                ),
                assetStore = store,
            )
            session.loadHome()
            val iCard = session.state.items.filterIsInstance<BoardItem.Word>().first { it.card.word == "I" }
            session.tap(iCard)
            assertEquals(listOf("I"), session.state.strip.chips.map { it.spokenText })
            assertEquals("eye", speaker.lastUtteranceSpeechString)

            // 3. Message bar speak for lone "I" and for full sentence "I want pizza".
            session.speakBar()
            assertEquals("eye", speaker.lastUtteranceSpeechString)

            val sentenceSession = BoardSession(
                repository = repo,
                speaker = speaker,
                overlays = MemoryBoardOverlayStore(),
                preferences = MemoryProfilePreferencesStore(
                    ProfilePreferences(
                        voice = VoiceSettings(buttonsUseDeviceVoice = true),
                        messageBar = MessageBarSettings(speakOnTap = false, clearAfterSpeak = false),
                    ),
                ),
                assetStore = store,
            )
            sentenceSession.loadHome()
            sentenceSession.tap(sentenceSession.state.items.filterIsInstance<BoardItem.Word>().first { it.card.word == "I" })
            sentenceSession.tap(sentenceSession.state.items.filterIsInstance<BoardItem.Word>().first { it.card.word == "want" })
            sentenceSession.addPhraseToMessageBar("pizza")
            sentenceSession.speakBar()
            assertEquals("I want pizza", speaker.lastUtteranceSpeechString)
        } finally {
            speaker.shutdown()
            cacheDir.deleteRecursively()
        }
    }
}
