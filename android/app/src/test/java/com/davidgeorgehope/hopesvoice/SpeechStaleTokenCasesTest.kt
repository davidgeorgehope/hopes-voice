package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.speech.SpeechPlaybackGate
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * tests/shared/cases/speech-stale-token.json (#154): a stopped or replaced spoken sequence
 * never starts a stale next step and ignores stale completion callbacks.
 */
class SpeechStaleTokenCasesTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun sharedCaseFile(): File {
        val candidates = listOf(
            File("../tests/shared/cases/speech-stale-token.json"),
            File("../../tests/shared/cases/speech-stale-token.json"),
            File("tests/shared/cases/speech-stale-token.json"),
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("Could not locate tests/shared/cases/speech-stale-token.json from ${File(".").absolutePath}")
    }

    @Test
    fun sharedStaleTokenCasesPass() {
        val root = json.parseToJsonElement(sharedCaseFile().readText()).jsonObject
        val cases = root.getValue("cases").jsonArray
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
                    "stop" -> {
                        gate.stop()
                    }
                    "start_step" -> {
                        val seq = ev.getValue("seq").jsonPrimitive.content
                        val word = ev.getValue("word").jsonPrimitive.content
                        val gen = seqGen.getValue(seq)
                        val started = gate.tryStartStep(gen, word)
                        if (started != null) {
                            seqUtterance[seq] = started.utteranceId
                            spoken += started.item
                        }
                    }
                    "complete" -> {
                        val seq = ev.getValue("seq").jsonPrimitive.content
                        val gen = seqGen.getValue(seq)
                        val started = gate.onFinished(gen, seqUtterance[seq])
                        if (started != null) {
                            seqUtterance[seq] = started.utteranceId
                            spoken += started.item
                        }
                    }
                    else -> error("Unknown op '$op' in case '$id'")
                }
            }

            val expectedSpoken = obj.getValue("expected_spoken").jsonArray.map { it.jsonPrimitive.content }
            val expectedPlaying = obj.getValue("expected_playing").jsonPrimitive.boolean
            val expectedPending = obj.getValue("expected_pending").jsonPrimitive.int

            assertEquals("spoken mismatch for $id", expectedSpoken, spoken)
            assertEquals("playing mismatch for $id", expectedPlaying, gate.isPlaying)
            assertEquals("pending mismatch for $id", expectedPending, gate.pendingCount)
        }
    }

    @Test
    fun staleUtteranceIdCallbackIsIgnored() {
        val gate = SpeechPlaybackGate<String>()
        val (_, first) = gate.enqueue(listOf("more", "please"), flush = true)
        val firstId = requireNotNull(first).utteranceId
        assertTrue(firstId.startsWith("hv-1-"))

        val (_, second) = gate.enqueue(listOf("stop", "now"), flush = true)
        val secondId = requireNotNull(second).utteranceId
        assertTrue(secondId.startsWith("hv-2-"))

        // Late onDone/onError for first utterance must not advance the second sequence.
        assertNull(gate.onUtteranceFinished(firstId))
        assertTrue(gate.isPlaying)
        assertEquals(1, gate.pendingCount)

        // Completion of the active second utterance advances to "now".
        val next = gate.onUtteranceFinished(secondId)
        assertEquals("now", next?.item)
        assertTrue(gate.isPlaying)
        assertEquals(0, gate.pendingCount)

        // Final completion leaves gate idle.
        assertNull(gate.onUtteranceFinished(next?.utteranceId))
        assertFalse(gate.isPlaying)
    }
}
