package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardJson
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.HttpGetter
import com.davidgeorgehope.hopesvoice.data.ImageCache
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.IOException
import java.nio.file.Files

class AssetStoreTest {
    private fun tempStore(): AssetStore =
        AssetStore(Files.createTempDirectory("hv-cache-").toFile())

    @Test
    fun imageCacheMissThenHit() {
        val store = tempStore()
        assertFalse(store.hasImage("want"))
        assertNull(store.readImage("want"))
        assertTrue(store.writeImage("want", TINY_PNG))
        assertTrue(store.hasImage("want"))
        assertArrayEquals(TINY_PNG, store.readImage("want"))
        assertTrue(store.imagePath("want")!!.endsWith("want/image.png"))
    }

    @Test
    fun safeSlugStopsPathTraversal() {
        val store = tempStore()
        assertTrue(store.writeImage("../escape", TINY_PNG))
        assertTrue(store.hasImage("../escape"))
        val path = store.imageFile("../escape").canonicalPath
        assertTrue(path.contains("${store.root.canonicalPath}${File.separator}assets"))
        assertFalse(path.contains("${store.root.canonicalPath}${File.separator}.."))
        assertEquals(".._escape", AssetStore.safeSlug("../escape"))
        assertEquals("core_i", AssetStore.safeSlug("core:i"))
    }

    @Test
    fun saveAndLoadBoardByFolder() {
        val store = tempStore()
        val root = BoardJson.decodeBoard(BundledFixtures.ROOT_JSON)
        val food = BoardJson.decodeBoard(BundledFixtures.FOOD_JSON)
        store.saveBoard(root)
        store.saveBoard(food)

        val loadedRoot = store.loadBoard(null)
        assertNotNull(loadedRoot)
        assertEquals(root.folderId, loadedRoot!!.folderId)
        assertEquals(root.items.map { it.slug }, loadedRoot.items.map { it.slug })
        assertEquals("want", loadedRoot.items.first { it.slug == "want" }.word)

        val loadedFood = store.loadBoard("food")
        assertNotNull(loadedFood)
        assertEquals("food", loadedFood!!.folderId)
        assertEquals(listOf("juice", "ice-cream"), loadedFood.items.map { it.slug })
        assertNull(store.loadBoard("missing"))
    }

    companion object {
        /** Any non-empty payload is enough to exercise the disk cache. */
        val TINY_PNG: ByteArray = "hv-test-picture".toByteArray()
    }
}

class ImageCacheTest {
    @Test
    fun resolveRelativeAndAbsoluteUrls() {
        val base = "https://hopesvoice.davidgeorgehope.com"
        assertEquals(
            "$base/assets/want/image.png",
            ImageCache.resolveAssetUrl(base, "/assets/want/image.png"),
        )
        assertEquals(
            "$base/system/folder.png",
            ImageCache.resolveAssetUrl("$base/", "system/folder.png"),
        )
        assertEquals(
            "https://cdn.example/pic.png",
            ImageCache.resolveAssetUrl(base, "https://cdn.example/pic.png"),
        )
        assertNull(ImageCache.resolveAssetUrl(base, ""))
        assertNull(ImageCache.resolveAssetUrl(base, "   "))
    }

    @Test
    fun fetchIsCacheHitOnSecondCallAndSkipsNetwork() {
        val store = AssetStore(Files.createTempDirectory("hv-img-").toFile())
        val http = CountingGetter(AssetStoreTest.TINY_PNG)
        val cache = ImageCache(store, http, "https://hopesvoice.davidgeorgehope.com")

        val miss = cache.fetch("want", "/assets/want/image.png")
        assertFalse(miss.cacheHit)
        assertArrayEquals(AssetStoreTest.TINY_PNG, miss.bytes)
        assertEquals(1, http.calls)
        assertEquals("https://hopesvoice.davidgeorgehope.com/assets/want/image.png", http.urls.single())

        val hit = cache.fetch("want", "/assets/want/image.png")
        assertTrue(hit.cacheHit)
        assertArrayEquals(AssetStoreTest.TINY_PNG, hit.bytes)
        assertEquals(1, http.calls)
    }

    @Test
    fun offlineMissIsEmptyAndOfflineHitUsesDisk() {
        val store = AssetStore(Files.createTempDirectory("hv-off-").toFile())
        val down = HttpGetter { throw IOException("offline") }
        val empty = ImageCache(store, down, "https://hopesvoice.davidgeorgehope.com")
        val miss = empty.fetch("want", "/assets/want/image.png")
        assertNull(miss.bytes)
        assertFalse(miss.cacheHit)

        store.writeImage("want", AssetStoreTest.TINY_PNG)
        val hit = empty.fetch("want", "/assets/want/image.png")
        assertTrue(hit.cacheHit)
        assertArrayEquals(AssetStoreTest.TINY_PNG, hit.bytes)
    }

    private class CountingGetter(private val body: ByteArray) : HttpGetter {
        var calls = 0
        val urls = mutableListOf<String>()
        override fun get(url: String): ByteArray {
            calls += 1
            urls += url
            return body
        }
    }
}
