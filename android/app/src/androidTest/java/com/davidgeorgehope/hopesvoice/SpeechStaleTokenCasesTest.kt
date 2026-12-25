package com.davidgeorgehope.hopesvoice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.davidgeorgehope.hopesvoice.speech.AndroidTtsSpeaker
import com.davidgeorgehope.hopesvoice.speech.SpeechPart
import com.davidgeorgehope.hopesvoice.speech.SpeechPlaybackGate
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * tests/shared/cases/speech-stale-token.json on an Android emulator (#154): verifies the shared
 * stale-token cases and exercises the real [AndroidTtsSpeaker] stop/replace lifecycle.
 */
@RunWith(AndroidJUnit4::class)
class SpeechStaleTokenCasesTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun sharedStaleTokenCasesPassOnDevice() {
        val assets = InstrumentationRegistry.getInstrumentation().context.assets
        val text = assets.open("cases/speech-stale-token.json").bufferedReader().use { it.readText() }
        val cases = json.parseToJsonElement(text).jsonObject.getValue("cases").jsonArray
        assertTrue(cases.isNotEmpty())

        for (caseEl in cases) {
            val obj = caseEl.jsonObject
            val id = obj.getValue("id").jsonPrimitive.content
            val gate = SpeechPlaybackGate<String>()
            val seqGen = mutableMapOf<String, Long>()
            val seqUtterance = mutableMapOf<String, String?>()
            val spoken = mutableListOf<String>()

            for (evEl in obj.getValue("events").jsonArray) {
                val ev = evEl.jsonObject
                when (val op = ev.getValue("op").jsonPrimitive.content) {
                    "start_sequence" -> {
                        val seq = ev.getValue("seq").jsonPrimitive.content
                        val steps = ev.getValue("steps").jsonArray.map { it.jsonPrimitive.content }
                        val (gen, started) = gate.enqueue(steps, flush = true)
                        seqGen[seq] = gen
                        seqUtterance[seq] = started?.utteranceId
                        if (started != null) spoken += started.item
                    }
                    "tap" -> {
                        val seq = ev.getValue("seq").jsonPrimitive.content
                        val word = ev.getValue("word").jsonPrimitive.content
                        val (gen, started) = gate.enqueue(listOf(word), flush = true)
                        seqGen[seq] = gen
                        seqUtterance[seq] = started?.utteranceId
                        if (started != null) spoken += started.item
                    }
                    "stop" -> gate.stop()
                    "start_step" -> {
                        val seq = ev.getValue("seq").jsonPrimitive.content
                        val word = ev.getValue("word").jsonPrimitive.content
                        val started = gate.tryStartStep(seqGen.getValue(seq), word)
                        if (started != null) {
                            seqUtterance[seq] = started.utteranceId
                            spoken += started.item
                        }
                    }
                    "complete" -> {
                        val seq = ev.getValue("seq").jsonPrimitive.content
                        val started = gate.onFinished(seqGen.getValue(seq), seqUtterance[seq])
                        if (started != null) {
                            seqUtterance[seq] = started.utteranceId
                            spoken += started.item
                        }
                    }
                    else -> error("Unknown op '$op' in case '$id'")
                }
            }

            assertEquals("spoken mismatch for $id", obj.getValue("expected_spoken").jsonArray.map { it.jsonPrimitive.content }, spoken)
            assertEquals("playing mismatch for $id", obj.getValue("expected_playing").jsonPrimitive.boolean, gate.isPlaying)
            assertEquals("pending mismatch for $id", obj.getValue("expected_pending").jsonPrimitive.int, gate.pendingCount)
        }
    }

    @Test
    fun realAndroidTtsSpeakerStopAndReplaceDropStaleSteps() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val speaker = AndroidTtsSpeaker(context)
        try {
            // Allow TTS init if available, though stop/replace generation checks work before or after init.
            Thread.sleep(300)

            val gen0 = speaker.currentGeneration
            speaker.speakParts(
                listOf(
                    SpeechPart.Text("more"),
                    SpeechPart.Text("please"),
                    SpeechPart.Text("now"),
                ),
                volume = 0f,
            )
            val genAfterSeq = speaker.currentGeneration
            assertTrue("speakParts must advance generation", genAfterSeq > gen0)

            speaker.stop()
            val genAfterStop = speaker.currentGeneration
            assertTrue("stop must advance generation", genAfterStop > genAfterSeq)
            assertFalse("stop must clear playback", speaker.isPlaybackActive)
            assertEquals("stop must clear queued steps", 0, speaker.pendingQueueSize)

            // Replace a multi-part sequence immediately with a single tap utterance.
            speaker.speakParts(
                listOf(SpeechPart.Text("first"), SpeechPart.Text("second")),
                volume = 0f,
            )
            val genSeq2 = speaker.currentGeneration
            speaker.speak("help", volume = 0f, flush = true)
            val genTap = speaker.currentGeneration
            assertTrue("tap must replace active sequence generation", genTap > genSeq2)
            assertEquals("tap must clear old queued steps", 0, speaker.pendingQueueSize)
            assertEquals("help", speaker.lastUtteranceSpeechString)

            // Give any late callbacks time to arrive and confirm nothing stale restarts.
            Thread.sleep(250)
            assertEquals("help", speaker.lastUtteranceSpeechString)
            speaker.stop()
            assertFalse(speaker.isPlaybackActive)
            assertEquals(0, speaker.pendingQueueSize)
        } finally {
            speaker.shutdown()
        }
    }
}
