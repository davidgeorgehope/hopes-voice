package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.FileRecentsStore
import com.davidgeorgehope.hopesvoice.data.Recents
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.io.path.createTempDirectory

class RecentsTest {
    @Test
    fun sanitizedIsMostRecentFirstUniqueCappedAndNeverCore() {
        assertEquals(emptyList<String>(), Recents.sanitized(emptyList()))
        assertEquals(listOf("a", "b"), Recents.sanitized(listOf("", "a", "a", "b")))
        assertEquals(emptyList<String>(), Recents.sanitized(listOf("i", "want", "more", "help", "stop", "go")))
        assertEquals(emptyList<String>(), Recents.sanitized(listOf("core:want", "core:i")))
        assertEquals(emptyList<String>(), Recents.sanitized(listOf("typed:hello")))
        assertEquals(
            (0 until Recents.LIMIT).map { "w$it" },
            Recents.sanitized((0 until 20).map { "w$it" }),
        )
        assertEquals(6, Recents.LIMIT)
    }

    @Test
    fun recordInsertsFrontAndSkipsCores() {
        val after = Recents.record(emptyList(), listOf("i", "want", "juice", "ice-cream"))
        assertEquals(listOf("ice-cream", "juice"), after)
        assertEquals(listOf("juice", "ice-cream"), Recents.record(after, listOf("juice")))
    }

    @Test
    fun fileStoreTrimsLegacyEightEntriesCoresAndDuplicates() {
        val dir = createTempDirectory("hv-recents").toFile()
        val file = File(dir, "recents.json")
        val legacy = """["i","juice","want","juice","daddy","mommy","car","ball","cookie","milk","go"]"""
        file.writeText(legacy)
        val store = FileRecentsStore(file)
        assertEquals(listOf("juice", "daddy", "mommy", "car", "ball", "cookie"), store.read())
        store.write(Recents.record(store.read(), listOf("apple")))
        assertEquals(listOf("apple", "juice", "daddy", "mommy", "car", "ball"), store.read())
        assertTrue(Recents.isCoreSlug("want"))
        assertFalse(Recents.isCoreSlug("juice"))
    }
}
