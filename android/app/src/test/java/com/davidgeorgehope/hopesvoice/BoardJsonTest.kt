package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardItemKind
import com.davidgeorgehope.hopesvoice.data.BoardJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class BoardJsonTest {
    @Test
    fun decodeLiveShapedRootJson() {
        val board = BoardJson.decodeBoard(ROOT_JSON)
        assertNull(board.folderId)
        assertEquals(3, board.count)
        assertEquals(3, board.items.size)

        val food = board.items.first { it.kind == BoardItemKind.FOLDER }
        assertEquals("food", food.slug)
        assertEquals("Food", food.word)
        assertEquals("Food", food.name)
        assertEquals("/system/folder.png", food.imageUrl)
        assertNull(food.audioUrl)
        assertNull(food.folderId)
        assertEquals(listOf("juice", "ice-cream"), food.children)

        val want = board.items.first { it.slug == "want" }
        assertEquals(BoardItemKind.WORD, want.kind)
        assertEquals("want", want.word)
        assertEquals("/assets/want/image.png", want.imageUrl)
        assertEquals("/assets/want/audio.mp3", want.audioUrl)
        assertNull(want.folderId)
        assertNull(want.children)

        assertFalse(board.items.any { it.slug == "juice" })
        assertFalse(board.items.any { it.slug == "ice-cream" })
    }

    @Test
    fun decodeFolderQueryJson() {
        val board = BoardJson.decodeBoard(FOOD_JSON)
        assertEquals("food", board.folderId)
        assertEquals(2, board.count)
        assertEquals(listOf(BoardItemKind.WORD, BoardItemKind.WORD), board.items.map { it.kind })
        assertEquals(setOf("juice", "ice-cream"), board.items.map { it.slug }.toSet())
        val juice = board.items.first { it.slug == "juice" }
        assertEquals("juice", juice.word)
        assertEquals("food", juice.folderId)
    }

    @Test
    fun ignoreUnknownKeysAndMissingKind() {
        val item = BoardJson.decodeItem(
            """
            {
              "word": "want",
              "slug": "want",
              "image_path": "/opt/ignored/image.png",
              "image_url": "/assets/want/image.png",
              "audio_url": "/assets/want/audio.mp3"
            }
            """.trimIndent(),
        )
        assertEquals(BoardItemKind.WORD, item.kind)
        assertEquals("want", item.slug)
        assertEquals("/assets/want/image.png", item.imageUrl)
    }

    @Test
    fun unwrapNestedFolderWrapper() {
        val item = BoardJson.decodeItem(
            """
            {
              "folder": {
                "kind": "folder",
                "word": "Toys",
                "slug": "toys",
                "name": "Toys",
                "image_url": "/system/folder.png",
                "folder_id": null,
                "children": []
              }
            }
            """.trimIndent(),
        )
        assertEquals(BoardItemKind.FOLDER, item.kind)
        assertEquals("toys", item.slug)
        assertEquals("Toys", item.displayName)
    }

    @Test
    fun countDefaultsToItemSize() {
        val board = BoardJson.decodeBoard("""{ "items": [], "folder_id": null }""")
        assertEquals(0, board.count)
        assertNull(board.folderId)
    }

    companion object {
        const val ROOT_JSON = """
        {
          "items": [
            {
              "kind": "folder",
              "word": "Food",
              "slug": "food",
              "name": "Food",
              "image_url": "/system/folder.png",
              "folder_id": null,
              "children": ["juice", "ice-cream"],
              "created_at": "2026-09-16T02:47:27.620828+00:00"
            },
            {
              "word": "want",
              "slug": "want",
              "image_path": "/opt/bestwishes/data/cards/want/image.png",
              "image_url": "/assets/want/image.png",
              "audio_url": "/assets/want/audio.mp3",
              "created_at": "2026-09-16T00:47:00.603954+00:00",
              "kind": "word",
              "folder_id": null
            },
            {
              "word": "help",
              "slug": "help",
              "image_url": "/assets/help/image.png",
              "audio_url": "/assets/help/audio.mp3",
              "kind": "word",
              "folder_id": null
            }
          ],
          "folder_id": null,
          "count": 3
        }
        """

        const val FOOD_JSON = """
        {
          "items": [
            {
              "word": "juice",
              "slug": "juice",
              "image_url": "/assets/juice/image.png",
              "audio_url": "/assets/juice/audio.mp3",
              "kind": "word",
              "folder_id": "food"
            },
            {
              "word": "ice cream",
              "slug": "ice-cream",
              "image_url": "/assets/ice-cream/image.png",
              "audio_url": "/assets/ice-cream/audio.mp3",
              "kind": "word",
              "folder_id": "food"
            }
          ],
          "folder_id": "food",
          "count": 2
        }
        """
    }
}
