package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoundedCache
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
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

    @Test
    fun aTileDecodesAtItsOwnSizeNotLarger() {
        // A phone tile is about 57 dp wide: 149 px at 2.6x. Never below 96 px, never above the 384 px default.
        assertEquals(149, BoundedCache.tileEdge(57.0, 2.6))
        assertEquals(96, BoundedCache.tileEdge(20.0, 1.0))
        assertEquals(BoundedCache.DEFAULT_MAX_EDGE, BoundedCache.tileEdge(400.0, 3.0))
    }

    @Test
    fun aWholeFolderOfPhoneTilesStaysCached() {
        // 512 px pictures at a phone tile's edge decode at half size; a 60-picture folder must fit, or every reopen decodes again.
        val edge = BoundedCache.tileEdge(57.0, 2.6)
        val side = 512 / BoundedCache.sampleSize(512, 512, edge)
        val folder = 60
        assertTrue("$folder pictures of ${side}px must fit the entry limit", folder <= BoundedCache.TILE_CACHE_ENTRIES)
        assertTrue("$folder pictures of ${side}px must fit the byte limit", folder.toLong() * side * side * 4 <= BoundedCache.TILE_CACHE_BYTES)
    }
}
