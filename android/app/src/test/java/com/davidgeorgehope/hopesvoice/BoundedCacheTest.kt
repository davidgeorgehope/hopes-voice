package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoundedCache
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BoundedCacheTest {
    @Test
    fun evictsLeastRecentlyUsedWhenTheEntryCapIsHit() {
        val cache = BoundedCache<ByteArray>(maxEntries = 2, maxBytes = 10_000, sizeOf = { it.size })
        cache.put("a", byteArrayOf(1))
        cache.put("b", byteArrayOf(2))
        cache.get("a")
        cache.put("c", byteArrayOf(3))
        assertNull(cache.get("b"))
        assertEquals(1, cache.get("a")!![0].toInt())
        assertEquals(3, cache.get("c")!![0].toInt())
        assertEquals(2, cache.size)
    }

    @Test
    fun evictsUntilUnderTheByteBudget() {
        val cache = BoundedCache<ByteArray>(maxEntries = 10, maxBytes = 4, sizeOf = { it.size })
        cache.put("a", ByteArray(2))
        cache.put("b", ByteArray(2))
        cache.put("c", ByteArray(3))
        assertNull(cache.get("a"))
        assertNull(cache.get("b"))
        assertEquals(3, cache.byteSize)
        assertEquals(1, cache.size)
    }

    @Test
    fun sampleSizeKeepsTheLongSideAtLeastTheTarget() {
        assertEquals(1, BoundedCache.sampleSize(100, 80, 384))
        assertEquals(1, BoundedCache.sampleSize(384, 384, 384))
        assertEquals(2, BoundedCache.sampleSize(800, 600, 384))
        assertEquals(4, BoundedCache.sampleSize(2000, 1000, 384))
        assertEquals(1, BoundedCache.sampleSize(0, 10, 384))
    }
}
