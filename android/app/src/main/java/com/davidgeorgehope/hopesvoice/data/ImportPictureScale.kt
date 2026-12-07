package com.davidgeorgehope.hopesvoice.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream

/**
 * Pictures that come in with an imported board are shrunk to a button-sized PNG (longest side [MAX_SIDE], the same
 * side the editor photo uses). A family board's pictures can be 1000+ px; drawing a folder of them at full size
 * took 300 ms on a phone emulator, where iOS draws the same folder in 40 ms from its thumbnail cache.
 */
object ImportPictureScale {
    const val MAX_SIDE = PhotoPrep.SIDE

    /** [bytes] unchanged when it is already small, is not an image, or cannot be re-encoded. */
    fun fit(bytes: ByteArray, maxSide: Int = MAX_SIDE): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        if (longest <= maxSide) return bytes
        val sample = BoundedCache.sampleSize(bounds.outWidth, bounds.outHeight, maxSide)
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: return bytes
        val scale = maxSide.toFloat() / maxOf(decoded.width, decoded.height)
        val scaled = if (scale >= 1f) decoded else Bitmap.createScaledBitmap(
            decoded, maxOf(1, Math.round(decoded.width * scale)), maxOf(1, Math.round(decoded.height * scale)), true,
        )
        val out = ByteArrayOutputStream()
        val ok = scaled.compress(Bitmap.CompressFormat.PNG, 100, out)
        if (scaled !== decoded) scaled.recycle()
        decoded.recycle()
        return if (ok) out.toByteArray() else bytes
    }
}
