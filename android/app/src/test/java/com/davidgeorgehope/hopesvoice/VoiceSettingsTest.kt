package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.VoiceSettings
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Caregivers choose the voice, rate and pitch per profile, as on iOS (#165). Ranges and steps match iOS Settings. */
class VoiceSettingsTest {
    @Test
    fun rateAndPitchStepAndClampLikeIos() {
        val v = VoiceSettings.DEFAULT
        assertEquals(1.0, v.rate, 0.0); assertEquals(1.0, v.pitch, 0.0)
        assertEquals(1.05, v.stepRate(+1).rate, 1e-9)
        assertEquals(0.95, v.stepPitch(-1).pitch, 1e-9)
        var fast = v; repeat(40) { fast = fast.stepRate(+1) }
        assertEquals(1.5, fast.rate, 1e-9)
        var slow = v; repeat(40) { slow = slow.stepRate(-1) }
        assertEquals(0.5, slow.rate, 1e-9)
        var high = v; repeat(40) { high = high.stepPitch(+1) }
        assertEquals(1.3, high.pitch, 1e-9)
        var low = v; repeat(40) { low = low.stepPitch(-1) }
        assertEquals(0.7, low.pitch, 1e-9)
        assertEquals(VoiceSettings("x", 1.5, 0.7), VoiceSettings("x", 9.0, 0.1).clamped())
    }

    @Test
    fun voiceIsSavedPerProfileAndReachesTheSpeaker() = runTest {
        val dir = Files.createTempDirectory("hv-voice-").toFile()
        val speaker = RecordingSpeaker()
        val prefs = FileProfilePreferencesStore(File(dir, "preferences.json"))
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker, preferences = prefs)
        session.loadHome()
        assertEquals(VoiceSettings.DEFAULT, speaker.voice)
        session.setVoice(VoiceSettings("en-gb-x-test", 1.25, 0.9))
        assertEquals(VoiceSettings("en-gb-x-test", 1.25, 0.9), speaker.voice)
        val again = FileProfilePreferencesStore(File(dir, "preferences.json")).read()
        assertEquals(VoiceSettings("en-gb-x-test", 1.25, 0.9), again.voice)
        val other = RecordingSpeaker()
        BoardSession(repository = BundledFixtures.repository(), speaker = other).loadHome()
        assertEquals("another profile keeps the default voice", VoiceSettings.DEFAULT, other.voice)
    }

    @Test
    fun anImportedSetupBringsItsRateAndPitch() = runTest {
        val speaker = RecordingSpeaker()
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker)
        val sample = javaClass.classLoader!!.getResource("sample.board.json")!!.readText()
        val doc = BoardImport.decodeAndValidate(sample)
        val withVoice = doc.copy(profile = doc.profile.copy(voice = doc.profile.voice.copy(rate = 0.8, pitch = 1.2)))
        session.importBoard(withVoice)
        session.loadHome()
        assertEquals(0.8, speaker.voice.rate, 1e-9)
        assertEquals(1.2, speaker.voice.pitch, 1e-9)
    }

    /** tests/shared/cases/voice-settings.json, the same data iOS BoardImportTests checks (#1). */
    @Test
    fun sharedVoiceCases() = runTest {
        val shared = Json.parseToJsonElement(File("../../tests/shared/cases/voice-settings.json").readText()).jsonObject
        fun num(o: String, k: String) = shared[o]!!.jsonObject[k]!!.jsonPrimitive.double
        assertEquals(num("rate", "min"), VoiceSettings.RATE_MIN, 0.0)
        assertEquals(num("rate", "max"), VoiceSettings.RATE_MAX, 0.0)
        assertEquals(num("pitch", "min"), VoiceSettings.PITCH_MIN, 0.0)
        assertEquals(num("pitch", "max"), VoiceSettings.PITCH_MAX, 0.0)
        assertEquals(shared["step"]!!.jsonPrimitive.double, VoiceSettings.STEP, 0.0)
        assertEquals(num("default", "rate"), VoiceSettings.DEFAULT.rate, 0.0)
        assertEquals(num("default", "pitch"), VoiceSettings.DEFAULT.pitch, 0.0)
        val sample = javaClass.classLoader!!.getResource("sample.board.json")!!.readText()
        val doc = BoardImport.decodeAndValidate(sample)
        val cases = shared["cases"]!!.jsonArray.map { it.jsonObject }
        assert(cases.isNotEmpty())
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            val rate = c["rate"]!!.jsonPrimitive.double
            val pitch = c["pitch"]!!.jsonPrimitive.double
            val want = c["expect"]!!.jsonObject
            val wantRate = want["rate"]!!.jsonPrimitive.double
            val wantPitch = want["pitch"]!!.jsonPrimitive.double
            val clamped = VoiceSettings("x", rate, pitch).clamped()
            assertEquals(id, wantRate, clamped.rate, 1e-9)
            assertEquals(id, wantPitch, clamped.pitch, 1e-9)
            val speaker = RecordingSpeaker()
            val session = BoardSession(repository = BundledFixtures.repository(), speaker = speaker)
            session.importBoard(doc.copy(profile = doc.profile.copy(voice = doc.profile.voice.copy(rate = rate, pitch = pitch))))
            session.loadHome()
            assertEquals("$id (import)", wantRate, speaker.voice.rate, 1e-9)
            assertEquals("$id (import)", wantPitch, speaker.voice.pitch, 1e-9)
        }
    }
}
