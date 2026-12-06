package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.PhotoCrop
import com.davidgeorgehope.hopesvoice.data.PhotoPrep
import com.davidgeorgehope.hopesvoice.data.PictureSearch
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Button editor pictures (#167): the shared cases in tests/shared/cases/editor-pictures.json, plus saving on a button. */
class EditorPicturesTest {
    private val cases = Json.parseToJsonElement(File("../../tests/shared/cases/editor-pictures.json").readText()).jsonObject

    private fun card(word: String, image: Boolean = true) =
        WordCard(word = word, slug = word.lowercase().replace(" ", "-"), imageUrl = if (image) "/assets/$word/image.png" else "", audioUrl = "")

    private fun JsonElement.strings() = jsonArray.map { it.jsonPrimitive.content }
    private fun JsonElement.doubles() = jsonArray.map { it.jsonPrimitive.double }

    @Test
    fun sharedSearchCases() {
        val search = cases["search"]!!.jsonArray.map { it.jsonObject }
        assertEquals(3, search.size)
        for (c in search) {
            val cards = c["words"]!!.strings().map { card(it) } + (c["no_picture"]?.strings() ?: emptyList()).map { card(it, image = false) }
            val got = PictureSearch.matches(cards, c["query"]!!.jsonPrimitive.content).map { it.word }
            assertEquals(c["id"]!!.jsonPrimitive.content, c["expect"]!!.strings(), got)
        }
    }

    @Test
    fun sharedCropCases() {
        assertEquals(cases["max_zoom"]!!.jsonPrimitive.double, PhotoCrop.MAX_ZOOM, 0.0)
        assertEquals(cases["side"]!!.jsonPrimitive.content.toInt(), PhotoPrep.SIDE)
        val crop = cases["crop"]!!.jsonArray.map { it.jsonObject }
        assertEquals(5, crop.size)
        for (c in crop) {
            val photo = c["photo"]!!.doubles()
            val offset = c["offset"]!!.doubles()
            val r = PhotoPrep.cropRect(photo[0].toInt(), photo[1].toInt(), PhotoCrop(c["zoom"]!!.jsonPrimitive.double, offset[0], offset[1]))
            val expect = c["expect"]!!.doubles()
            val id = c["id"]!!.jsonPrimitive.content
            assertEquals(id, expect[0], r.x, 0.01)
            assertEquals(id, expect[1], r.y, 0.01)
            assertEquals(id, expect[2], r.width, 0.01)
            assertEquals(id, r.width, r.height, 0.0)
        }
    }

    @Test
    fun aNewPictureReplacesTheButtonsPictureAndAFoundOneIsCopied() = runTest {
        val store = AssetStore(Files.createTempDirectory("hv-pic-").toFile())
        val session = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker(), assetStore = store)
        session.loadHome()
        val jpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 1, 2, 3)
        assertTrue(session.setButtonPicture("want", jpeg))
        assertArrayEquals(jpeg, store.readImage("want"))
        assertFalse("an empty picture changes nothing", session.setButtonPicture("want", ByteArray(0)))
        assertTrue(session.usePictureFrom("juice", fromSlug = "want"))
        assertArrayEquals(jpeg, store.readImage("juice"))
        assertFalse("no picture to copy", session.usePictureFrom("juice", fromSlug = "nothing-here"))
        assertEquals(listOf("want"), session.pictureSearch("wan").map { it.slug })
    }
}
