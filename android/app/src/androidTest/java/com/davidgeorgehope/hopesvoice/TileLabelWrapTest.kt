package com.davidgeorgehope.hopesvoice

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.ButtonDisplay
import com.davidgeorgehope.hopesvoice.data.ButtonTextSize
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.ui.PecsBoardTile
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * #200: a word on a button never breaks between letters. Each case draws a label on a narrow tile, as a tablet tile
 * (fixed label size before the fix) or a phone tile, and compares it with the same label on a tile wide enough to hold
 * it on one line. A word that broke onto two lines makes a taller label band than the wide tile's, which fails.
 */
@RunWith(AndroidJUnit4::class)
class TileLabelWrapTest {
    @get:Rule
    val compose = createComposeRule()

    private data class Case(val word: String, val narrowDp: Int, val phone: Boolean, val textSize: ButtonTextSize, val fontScale: Float)

    private fun shot(tag: String): Bitmap =
        compose.onNodeWithTag(tag).captureToImage().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false)

    /** Runs of rows in the bottom 45% of the tile that contain dark label ink. */
    private fun labelBands(bmp: Bitmap): List<Pair<Int, Int>> {
        val from = (bmp.height * 0.55).toInt()
        val bands = mutableListOf<Pair<Int, Int>>()
        var start = -1
        for (y in from until bmp.height) {
            var ink = false
            for (x in 0 until bmp.width) {
                val c = bmp.getPixel(x, y)
                val lum = (((c shr 16) and 0xFF) + ((c shr 8) and 0xFF) + (c and 0xFF)) / 3
                if (lum < 90) { ink = true; break }
            }
            if (ink && start < 0) start = y
            if (!ink && start >= 0) { bands.add(start to y - 1); start = -1 }
        }
        if (start >= 0) bands.add(start to bmp.height - 1)
        return bands.filter { it.second - it.first >= 2 }
    }

    private fun save(name: String, bmp: Bitmap) {
        val dir = File(InstrumentationRegistry.getInstrumentation().targetContext.getExternalFilesDir(null), "label-shots")
        dir.mkdirs()
        File(dir, name + ".png").outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Composable
    private fun Tile(tag: String, word: String, widthDp: Int, phone: Boolean, textSize: ButtonTextSize, fontScale: Float) {
        val base = LocalDensity.current
        CompositionLocalProvider(LocalDensity provides Density(base.density, fontScale)) {
            Box(Modifier.width(widthDp.dp).background(Color.Black).testTag(tag)) {
                PecsBoardTile(
                    item = BoardItem.Word(WordCard(word = word, slug = word.replace(' ', '-'), imageUrl = "")),
                    imagePath = null,
                    onClick = {},
                    display = ButtonDisplay(textSize = textSize),
                    phoneCellWidth = if (phone) widthDp.toDouble() else null,
                )
            }
        }
    }

    private val cases = listOf(
        Case("down", 64, phone = false, textSize = ButtonTextSize.MEDIUM, fontScale = 1f),
        Case("down", 56, phone = false, textSize = ButtonTextSize.LARGE, fontScale = 1f),
        Case("down", 64, phone = false, textSize = ButtonTextSize.LARGE, fontScale = 1.3f),
        Case("down", 48, phone = false, textSize = ButtonTextSize.LARGE, fontScale = 2f),
        Case("down", 60, phone = true, textSize = ButtonTextSize.LARGE, fontScale = 1.3f),
        Case("little", 56, phone = false, textSize = ButtonTextSize.LARGE, fontScale = 1f),
        Case("where", 56, phone = false, textSize = ButtonTextSize.LARGE, fontScale = 1.3f),
        Case("Social Skills", 64, phone = false, textSize = ButtonTextSize.MEDIUM, fontScale = 1f),
    )

    @Test
    fun narrowTilesKeepWordsWhole() {
        val current = mutableStateOf(0)
        compose.setContent {
            val c = cases[current.value]
            Column(Modifier.background(Color.Black).padding(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Tile("narrow", c.word, c.narrowDp, c.phone, c.textSize, c.fontScale)
                    Tile("wide", c.word, 220, c.phone, c.textSize, c.fontScale)
                }
            }
        }
        val failures = mutableListOf<String>()
        cases.forEachIndexed { i, c ->
            compose.runOnIdle { current.value = i }
            compose.waitForIdle()
            val narrow = shot("narrow")
            val wide = shot("wide")
            val kind = if (c.phone) "phone" else "tablet"
            val name = "case" + i + "-" + c.word.replace(' ', '_') + "-" + c.narrowDp + "dp-" + kind + "-" + c.textSize.name.lowercase() + "-font" + c.fontScale
            save(name + "-narrow", narrow)
            save(name + "-wide", wide)
            val nb = labelBands(narrow)
            val wb = labelBands(wide)
            if (nb.isEmpty() || wb.isEmpty()) {
                failures += name + ": no label ink found (narrow " + nb + ", wide " + wb + ")"
                return@forEachIndexed
            }
            val nh = nb.last().second - nb.first().first + 1
            val wh = wb.last().second - wb.first().first + 1
            val oneWord = !c.word.contains(' ')
            if (oneWord && nh > wh * 1.3) failures += name + ": narrow label band " + nh + " px tall, wide " + wh + " px (word broke onto two lines?)"
            if (!oneWord && nb.size > 2) failures += name + ": two-word label uses " + nb.size + " lines"
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }
}
