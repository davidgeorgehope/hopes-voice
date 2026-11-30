package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.FOLDER_SHARE_FORMAT
import com.davidgeorgehope.hopesvoice.data.FolderPictureKind
import com.davidgeorgehope.hopesvoice.data.FolderShareException
import com.davidgeorgehope.hopesvoice.data.FolderShareIO
import com.davidgeorgehope.hopesvoice.data.ShareCard
import com.davidgeorgehope.hopesvoice.data.ShareFolder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FolderShareTest {
    private val photo = byteArrayOf(1, 2, 3, 4, 5, 9)
    private val picture = byteArrayOf(9, 8, 7)

    private fun sample(): com.davidgeorgehope.hopesvoice.data.FolderShare {
        return FolderShareIO.make(
            folderName = "Snacks",
            folders = listOf(
                ShareFolder(id = "snacks", name = "Snacks", parentId = null, memberSlugs = listOf("apple", "chips")),
                ShareFolder(id = "more", name = "More", parentId = "snacks", memberSlugs = listOf("grape")),
            ),
            cards = listOf(
                ShareCard(word = "apple", slug = "apple", imageURL = "/photos/apple.png"),
                ShareCard(word = "chips", slug = "chips"),
                ShareCard(word = "grape", slug = "grape"),
            ),
            images = mapOf("apple" to photo, "chips" to picture),
            kinds = mapOf("apple" to FolderPictureKind.FAMILY, "chips" to FolderPictureKind.APP),
            labels = mapOf("apple" to "Apple"),
        )
    }

    @Test
    fun encodeDecodeRoundTripPreservesShaAndCamelCaseFolders() {
        val share = sample()
        val json = FolderShareIO.encode(share)
        assertTrue(json.contains("\"format\":\"$FOLDER_SHARE_FORMAT\""))
        assertTrue(json.contains("\"parentId\""))
        assertTrue(json.contains("\"image_url\""))
        assertFalse(json.contains("\"imageURL\":"))
        val again = FolderShareIO.decode(json)
        assertEquals(share.folderName, again.folderName)
        assertEquals(listOf("snacks", "more"), again.folders.map { it.id })
        assertEquals("snacks", again.folders[1].parentId)
        assertEquals(listOf("apple", "chips", "grape"), again.cards.map { it.slug })
        assertEquals(FolderShareIO.sha256(photo), again.pictureSHA["apple"])
        assertTrue(again.pictures[again.pictureSHA["apple"]!!].contentEquals(photo))
        val preview = FolderShareIO.preview(again)
        assertEquals("Snacks", preview.folderName)
        assertTrue(preview.summary.contains("3 buttons"))
        assertTrue(preview.summary.contains("1 folder inside"))
        assertTrue(preview.summary.contains("1 family photo"))
        assertTrue(preview.summary.contains("1 picture made by the app"))
    }

    @Test
    fun damagedHashChangesNothing() {
        val json = FolderShareIO.encode(sample()).replace(
            FolderShareIO.sha256(photo),
            "0".repeat(64),
        )
        try {
            FolderShareIO.decode(json)
            throw AssertionError("expected hash mismatch")
        } catch (error: FolderShareException.PictureHashMismatch) {
            assertTrue(error.message!!.contains("apple"))
        }
    }

    @Test
    fun additiveImportRemapsCollidingIdsAndLeavesASecondCopy() {
        val share = sample()
        val first = FolderShareIO.applyAdditive(share, existingSlugs = setOf("apple", "snacks"))
        assertTrue(first.addedFolders.first().slug.startsWith("share-"))
        assertEquals("share-apple", first.addedWords.first { it.word == "Apple" || it.word == "apple" }.slug)
        assertEquals(first.addedFolders.first().slug, first.addedWords.first { it.word == "Apple" || it.word == "apple" }.folderId)
        val existing = first.addedFolders.map { it.slug }.toSet() + first.addedWords.map { it.slug }.toSet()
        val second = FolderShareIO.applyAdditive(share, existingSlugs = existing + setOf("apple", "snacks"))
        assertNotEquals(first.addedFolders.first().slug, second.addedFolders.first().slug)
        assertEquals(3, second.addedWords.size)
        assertTrue(second.pictures.containsKey(second.addedWords.first { it.word == "Apple" || it.word == "apple" }.slug))
    }

    @Test
    fun skippingFamilyPhotosLeavesAppPictures() {
        val share = FolderShareIO.make(
            folderName = "Snacks",
            folders = listOf(ShareFolder(id = "snacks", name = "Snacks", memberSlugs = listOf("apple", "chips"))),
            cards = listOf(ShareCard("apple", "apple"), ShareCard("chips", "chips")),
            images = mapOf("apple" to photo, "chips" to picture),
            kinds = mapOf("apple" to FolderPictureKind.FAMILY, "chips" to FolderPictureKind.APP),
            includeFamilyPhotos = false,
            includeAppPictures = true,
        )
        assertEquals(1, share.pictureSHA.size)
        assertEquals(FolderShareIO.sha256(picture), share.pictureSHA["chips"])
        assertFalse(share.pictureSHA.containsKey("apple"))
    }

    @Test
    fun fileNameCleansTheFolderTitle() {
        assertEquals("HopesVoice-Food-time.json", FolderShareIO.fileName("Food time!"))
        assertEquals("HopesVoice-folder.json", FolderShareIO.fileName("***"))
    }
}
