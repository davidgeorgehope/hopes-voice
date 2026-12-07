package com.davidgeorgehope.hopesvoice.data

/**
 * A small, evicting cache so a cheap tablet does not keep every decoded
 * picture in memory. Keys are path + max edge. Values are opaque payloads
 * (bitmap bytes in tests, Android Bitmaps at runtime).
 */
class BoundedCache<T>(
    private val maxEntries: Int = 48,
    private val maxBytes: Long = 8L * 1024L * 1024L,
    private val sizeOf: (T) -> Int,
) {
    private val map = LinkedHashMap<String, T>(16, 0.75f, true)
    private var bytes: Long = 0
    val size: Int get() = map.size
    val byteSize: Long get() = bytes

    @Synchronized
    fun get(key: String): T? = map[key]

    @Synchronized
    fun put(key: String, value: T): T {
        val existing = map.remove(key)
        if (existing != null) bytes -= sizeOf(existing).toLong()
        map[key] = value
        bytes += sizeOf(value).toLong()
        evict()
        return value
    }

    @Synchronized
    fun clear() {
        map.clear()
        bytes = 0
    }

    private fun evict() {
        val iterator = map.entries.iterator()
        while ((map.size > maxEntries || bytes > maxBytes) && iterator.hasNext()) {
            val oldest = iterator.next()
            iterator.remove()
            bytes -= sizeOf(oldest.value).toLong()
            if (bytes < 0) bytes = 0
        }
    }

    /** How to decode a picture for a tile: halve by [sample] (a power of two), then scale to [width] x [height]. */
    data class DecodePlan(val sample: Int, val width: Int, val height: Int)

    companion object {
        /** Decode-size target for a tile, in pixels, so large photos are downsampled. */
        const val DEFAULT_MAX_EDGE = 384

        /** Room for a folder of tile-sized pictures: a big family folder is 40 to 60 of them (#182). */
        const val TILE_CACHE_ENTRIES = 160
        const val TILE_CACHE_BYTES = 32L * 1024L * 1024L

        /** The longest side lands on [edge] (a 512 px picture for a 384 px tile is 384, not 512); a smaller picture is never enlarged. */
        fun decodePlan(width: Int, height: Int, edge: Int): DecodePlan {
            if (edge <= 0 || width <= 0 || height <= 0 || maxOf(width, height) <= edge) return DecodePlan(1, width, height)
            val sample = sampleSize(width, height, edge)
            val sampledW = (width + sample - 1) / sample
            val sampledH = (height + sample - 1) / sample
            val scale = edge.toDouble() / maxOf(sampledW, sampledH)
            if (scale >= 1.0) return DecodePlan(sample, sampledW, sampledH)
            return DecodePlan(
                sample,
                maxOf(1, Math.round(sampledW * scale).toInt()),
                maxOf(1, Math.round(sampledH * scale).toInt()),
            )
        }

        /** Decode edge for a tile [widthDp] wide at [density]: its own size in pixels, between 96 and the 384 default. */
        fun tileEdge(widthDp: Double, density: Double): Int =
            kotlin.math.ceil(widthDp * density).toInt().coerceIn(96, DEFAULT_MAX_EDGE)

        fun cacheKey(path: String, maxEdge: Int): String = "$path@$maxEdge"

        /**
         * The largest inSampleSize that still keeps the longer side at least [maxEdge].
         * Matches BitmapFactory's power-of-two rounding when applied by the caller.
         */
        fun sampleSize(width: Int, height: Int, maxEdge: Int): Int {
            if (maxEdge <= 0 || width <= 0 || height <= 0) return 1
            val longest = maxOf(width, height)
            var sample = 1
            while (longest / (sample * 2) >= maxEdge) sample *= 2
            return sample
        }
    }
}
