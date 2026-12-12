package com.davidgeorgehope.hopesvoice.data

/** One cell from CONTRACT `GET /v1/board` (`kind` word|folder). */
enum class BoardItemKind {
    WORD,
    FOLDER,
}

data class BoardPayloadItem(
    val kind: BoardItemKind,
    val slug: String,
    val word: String,
    val imageUrl: String,
    val audioUrl: String?,
    val folderId: String?,
    val children: List<String>?,
    val name: String?,
    val createdAt: String?,
) {
    val displayName: String get() = name ?: word

    fun asWord(): WordCard = WordCard(
        word = word,
        slug = slug,
        imageUrl = imageUrl,
        audioUrl = audioUrl.orEmpty(),
        createdAt = createdAt,
    )

    fun asFolder(): FolderCard = FolderCard(
        slug = slug,
        name = displayName,
        imageUrl = imageUrl.ifEmpty { null },
        folderId = folderId,
        children = children.orEmpty(),
        createdAt = createdAt,
    )
}

data class WordCard(
    val word: String,
    val slug: String,
    val imageUrl: String,
    val audioUrl: String = "",
    val createdAt: String? = null,
) {
    val displayName: String get() = word
}

data class FolderCard(
    val slug: String,
    val name: String,
    val imageUrl: String? = null,
    val folderId: String? = null,
    val children: List<String> = emptyList(),
    val createdAt: String? = null,
    /** Board to open for an imported folder cell. Null means open [slug]. */
    val targetId: String? = null,
)

sealed class BoardItem {
    abstract val slug: String
    abstract val displayName: String

    data class Word(val card: WordCard) : BoardItem() {
        override val slug: String get() = card.slug
        override val displayName: String get() = card.displayName
    }

    data class Folder(val folder: FolderCard) : BoardItem() {
        override val slug: String get() = folder.slug
        override val displayName: String get() = folder.name
    }

    val imageUrl: String?
        get() = when (this) {
            is Word -> card.imageUrl
            is Folder -> folder.imageUrl
        }
}

/** CONTRACT `GET /v1/board` and `GET /v1/board?folder_id=`. */
data class BoardResponse(
    val items: List<BoardPayloadItem>,
    val folderId: String?,
    val count: Int,
)

enum class BoardSource {
    API,
    CACHE,
    FIXTURE,
    IMPORTED,
}

data class MessageChip(
    val id: Long,
    val card: WordCard,
    /** A spoken form that differs from the button label. Null means the button's own word. */
    val text: String? = null,
) {
    val spokenText: String get() = text ?: card.word
}

data class MessageBarSettings(
    val speakOnTap: Boolean = true,
    val speakOnBarTap: Boolean = true,
    val clearAfterSpeak: Boolean = false,
) {
    companion object {
        /** A new profile, as iOS MessageBarSettings.default (the solid blue bar): Clear after speak is on (#1). */
        val DEFAULT = MessageBarSettings(clearAfterSpeak = true)

        /** Settings > Message bar switch titles, the same on iOS (tests/shared/cases/message-bar.json). */
        const val SPEAK_ON_TAP_TITLE = "Speak on tap"
        const val SPEAK_ON_BAR_TAP_TITLE = "Tap bar to speak"
        const val CLEAR_AFTER_SPEAK_TITLE = "Clear after speak"
    }
}

/** Ordered AAC message window. */
data class SentenceStrip(
    val chips: List<MessageChip> = emptyList(),
) {
    val isEmpty: Boolean get() = chips.isEmpty()
    val spokenSentence: String get() = chips.joinToString(" ") { it.spokenText }

    fun append(card: WordCard, text: String? = null, id: Long): SentenceStrip =
        copy(chips = chips + MessageChip(id = id, card = card, text = text))

    fun backspace(): SentenceStrip =
        if (chips.isEmpty()) this else copy(chips = chips.dropLast(1))

    fun clear(): SentenceStrip = copy(chips = emptyList())

    /** Change one chip's spoken form in place. The button (and its picture) stay the same. */
    fun replaceText(id: Long, text: String?): SentenceStrip =
        copy(chips = chips.map { if (it.id == id) it.copy(text = text) else it })
}
