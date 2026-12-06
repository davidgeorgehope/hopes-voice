package com.davidgeorgehope.hopesvoice.data

import kotlin.math.max
import kotlin.math.min

/** How a photo is framed in the square button picture: zoom 1...MAX_ZOOM, offset in units of the square's side. */
data class PhotoCrop(val zoom: Double = 1.0, val offsetX: Double = 0.0, val offsetY: Double = 0.0) {
    companion object {
        const val MAX_ZOOM = 4.0
    }
}

/** Turns a camera or library photo into a small square button picture (same math as iOS PhotoPrep). */
object PhotoPrep {
    /** Button pictures are drawn at most about 250 dp wide, so 512 px is sharp on every screen. */
    const val SIDE = 512
    const val JPEG_QUALITY = 80
    const val INTAKE_MAX_SIDE = 1600

    data class Rect(val x: Double, val y: Double, val width: Double, val height: Double)

    fun cropRect(width: Int, height: Int, crop: PhotoCrop): Rect {
        val c = clamped(crop, width, height)
        val square = min(width, height) / c.zoom
        val centerX = width / 2.0 - c.offsetX * square
        val centerY = height / 2.0 - c.offsetY * square
        return Rect(centerX - square / 2, centerY - square / 2, square, square)
    }

    /** Keeps the zoom in range and the square inside the photo, so the button never shows an empty edge. */
    fun clamped(crop: PhotoCrop, width: Int, height: Int): PhotoCrop {
        if (width <= 0 || height <= 0) return PhotoCrop()
        val zoom = min(max(crop.zoom, 1.0), PhotoCrop.MAX_ZOOM)
        val square = min(width, height) / zoom
        val maxX = (width - square) / 2 / square
        val maxY = (height - square) / 2 / square
        return PhotoCrop(zoom, min(max(crop.offsetX, -maxX), maxX), min(max(crop.offsetY, -maxY), maxY))
    }
}

/** Finds board pictures to reuse on a button: exact, then starts-with, then a word that starts with it, then contains. */
object PictureSearch {
    const val LIMIT = 60

    fun matches(
        cards: List<WordCard>,
        query: String,
        limit: Int = LIMIT,
        hasPicture: (WordCard) -> Boolean = { it.imageUrl.isNotEmpty() },
    ): List<WordCard> {
        val seen = HashSet<String>()
        val pool = cards.filter { hasPicture(it) && seen.add(it.slug) }
        val q = query.trim().lowercase()
        if (q.isEmpty()) return pool.sortedBy { it.word.lowercase() }.take(limit)
        fun rank(card: WordCard): Int? {
            val w = card.word.lowercase()
            return when {
                w == q -> 0
                w.startsWith(q) -> 1
                w.split(' ', '-').any { it.startsWith(q) } -> 2
                w.contains(q) -> 3
                else -> null
            }
        }
        return pool.mapNotNull { c -> rank(c)?.let { it to c } }
            .sortedWith(compareBy<Pair<Int, WordCard>>({ it.first }, { it.second.word.length }, { it.second.word.lowercase() }))
            .map { it.second }
            .take(limit)
    }
}
