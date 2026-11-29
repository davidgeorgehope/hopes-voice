package com.davidgeorgehope.hopesvoice.data

import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

fun interface HttpGetter {
    /** GET [url] and return the body bytes. Throws if the request fails. */
    fun get(url: String): ByteArray
}

class OkHttpGetter(
    private val client: OkHttpClient = ApiBoardRepository.defaultClient(),
) : HttpGetter {
    override fun get(url: String): ByteArray {
        val request = Request.Builder().url(url).get().build()
        client.newCall(request).execute().use { response ->
            val body = response.body?.bytes() ?: ByteArray(0)
            if (!response.isSuccessful) {
                throw IOException("GET $url failed: ${response.code}")
            }
            if (body.isEmpty()) throw IOException("GET $url returned an empty body")
            return body
        }
    }
}

data class ImageFetch(
    val bytes: ByteArray?,
    /** True when the bytes came from disk and no network call was made. */
    val cacheHit: Boolean,
    val path: String?,
)

/**
 * Resolves board `image_url` values against the API host, keeps a disk cache
 * keyed by slug, and stays quiet when the network is down if a file is already saved.
 */
class ImageCache(
    private val store: AssetStore,
    private val http: HttpGetter,
    private val baseUrl: String,
) {
    fun has(slug: String): Boolean = store.hasImage(slug)

    fun cached(slug: String): ByteArray? = store.readImage(slug)

    fun cachedPath(slug: String): String? = store.imagePath(slug)

    fun paths(): Map<String, String> = store.imagePaths()

    /** Paths keyed by the original slug, including slugs that were sanitized on disk. */
    fun pathsFor(slugs: Iterable<String>): Map<String, String> =
        slugs.mapNotNull { slug -> cachedPath(slug)?.let { slug to it } }.toMap()

    /**
     * Return cached bytes without touching the network. If the cache is empty,
     * GET the picture, write it, and return it. On a network error, return
     * whatever is already on disk (or null).
     */
    fun fetch(slug: String, imageUrl: String): ImageFetch {
        if (store.hasImage(slug)) {
            return ImageFetch(bytes = store.readImage(slug), cacheHit = true, path = store.imagePath(slug))
        }
        val url = resolveAssetUrl(baseUrl, imageUrl) ?: return ImageFetch(null, cacheHit = false, path = null)
        return try {
            val bytes = http.get(url)
            store.writeImage(slug, bytes)
            ImageFetch(bytes = store.readImage(slug), cacheHit = false, path = store.imagePath(slug))
        } catch (_: Exception) {
            ImageFetch(bytes = store.readImage(slug), cacheHit = store.hasImage(slug), path = store.imagePath(slug))
        }
    }

    companion object {
        fun resolveAssetUrl(baseUrl: String, imageUrl: String): String? {
            val path = imageUrl.trim()
            if (path.isEmpty()) return null
            if (path.startsWith("https://", ignoreCase = true) ||
                path.startsWith("http://", ignoreCase = true)
            ) {
                return path
            }
            val base = baseUrl.trim().trimEnd('/')
            if (base.isEmpty()) return null
            return if (path.startsWith("/")) "$base$path" else "$base/$path"
        }
    }
}
