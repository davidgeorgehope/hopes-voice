package com.davidgeorgehope.hopesvoice

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.davidgeorgehope.hopesvoice.data.ImportPictureScale
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream

@RunWith(AndroidJUnit4::class)
class ImportPictureScaleTest {
    private fun png(width: Int, height: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(0xFF3366CC.toInt())
        return ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }

    private fun size(bytes: ByteArray): Pair<Int, Int> {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
        return o.outWidth to o.outHeight
    }

    @Test
    fun aLargePictureIsShrunkToTheButtonSizeKeepingItsShape() {
        assertEquals(512 to 341, size(ImportPictureScale.fit(png(1200, 800))))
        assertEquals(512 to 512, size(ImportPictureScale.fit(png(1139, 1139))))
    }

    @Test
    fun aSmallPictureIsKeptAsIs() {
        val small = png(300, 200)
        assertArrayEquals(small, ImportPictureScale.fit(small))
    }

    @Test
    fun somethingThatIsNotAnImageIsKeptAsIs() {
        val junk = byteArrayOf(1, 2, 3, 4)
        assertArrayEquals(junk, ImportPictureScale.fit(junk))
    }
}
