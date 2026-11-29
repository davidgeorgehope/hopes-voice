package com.davidgeorgehope.hopesvoice.board

import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.WordCard

/**
 * Core-word home: high-frequency words a child can combine into many sentences, always in
 * the same spots so motor memory builds. A word that already has a button uses it (picture
 * and recorded voice later); the others are word tiles spoken with the device voice.
 *
 * Keep this list and column count in step with the iOS `CoreWords` type.
 */
object CoreWords {
    const val SLUG_PREFIX = "core:"
    const val STORE_FOLDER_ID = "core-words"
    const val COLUMNS_PER_ROW = 6

    val WORDS: List<String> = listOf(
        "I", "you", "want", "more", "go", "stop",
        "help", "like", "not", "it", "that", "here",
        "my", "me", "can", "do", "get", "look",
        "eat", "drink", "play", "put", "turn", "open",
        "big", "little", "good", "bad", "all", "done",
        "in", "on", "up", "down", "what", "where",
    )

    fun isCoreTile(card: WordCard): Boolean = card.slug.startsWith(SLUG_PREFIX)

    /**
     * Home items for the core layout: one per core word, then [folders].
     * [existing] finds a visible button whose label matches (case-insensitive).
     */
    fun items(
        existing: (String) -> WordCard?,
        folders: List<FolderCard>,
        words: List<String> = WORDS,
    ): List<BoardItem> {
        val tiles = words.map { word ->
            val card = existing(word) ?: WordCard(
                word = word,
                slug = SLUG_PREFIX + word.lowercase(),
                imageUrl = "",
                audioUrl = "",
            )
            BoardItem.Word(card)
        }
        return tiles + folders.map { BoardItem.Folder(it) }
    }
}
