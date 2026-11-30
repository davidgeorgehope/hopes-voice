package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.FileVoiceStore
import com.davidgeorgehope.hopesvoice.data.MemoryVoiceStore
import com.davidgeorgehope.hopesvoice.data.RecordedVoice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

class RecordedVoiceTest {
    @Test
    fun silentWavIsAValidFile() {
        val data = RecordedVoice.silentWav()
        assertTrue(data.size > 44)
        assertEquals("RIFF", data.copyOfRange(0, 4).toString(Charsets.US_ASCII))
        assertEquals("WAVE", data.copyOfRange(8, 12).toString(Charsets.US_ASCII))
    }

    @Test
    fun fileStoreWritesPlaysMarkerAndCanBeRemoved() {
        val dir = Files.createTempDirectory("hv-voice-").toFile()
        val store = FileVoiceStore(File(dir, "assets"))
        assertFalse(store.has("mama"))
        val voice = RecordedVoice.silentWav()
        assertTrue(store.write("mama", voice))
        assertTrue(store.has("mama"))
        assertTrue(store.read("mama")!!.contentEquals(voice))
        assertEquals(listOf("mama"), store.slugs())
        assertTrue(store.path("mama")!!.endsWith("voice.m4a"))
        store.delete("mama")
        assertFalse(store.has("mama"))
        assertTrue(store.slugs().isEmpty())
    }

    @Test
    fun memoryStoreAndEmptyBytesAreRejected() {
        val store = MemoryVoiceStore()
        assertFalse(store.write("mama", ByteArray(0)))
        assertTrue(store.write("mama", RecordedVoice.silentWav()))
        assertTrue(store.has("mama"))
        store.delete("mama")
        assertFalse(store.has("mama"))
    }

    @Test
    fun maxDurationIsThirtySeconds() {
        assertEquals(30.0, RecordedVoice.MAX_DURATION_SECONDS, 0.0)
    }
}
