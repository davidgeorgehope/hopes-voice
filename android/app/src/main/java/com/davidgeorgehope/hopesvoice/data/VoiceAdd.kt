package com.davidgeorgehope.hopesvoice.data

/**
 * Pure parse of a spoken transcript into a card word, plus the confirm → Add path.
 * Speech I/O lives in the recognizer; this type never talks to a mic or a paid API.
 */
object VoiceAdd {
    /**
     * `"add word X"`, `"add X"`, `"new card for X"`, or a bare word/phrase → X.
     * Longer prefixes win so `"add word juice"` → `"juice"`, not `"word juice"`.
     * Empty / whitespace / a prefix with nothing after it does not yield a card.
     */
    fun word(from: String): String? {
        val collapsed = normalized(from)
        if (collapsed.isEmpty()) return null
        val lower = collapsed.lowercase()
        val prefixes = listOf("new card for", "add word", "add")
        for (prefix in prefixes) {
            if (lower == prefix) return null
            val spaced = "$prefix "
            if (!lower.startsWith(spaced)) continue
            val remainder = normalized(collapsed.drop(spaced.length))
            return remainder.ifEmpty { null }
        }
        return collapsed
    }

    /**
     * Same path the confirm sheet Add button uses. Tries [cards] first (a fake in tests,
     * never production). If that is missing or fails, [localAdd] saves the word on this
     * device so Add still works offline.
     */
    fun confirm(
        word: String,
        folderId: String?,
        cards: CardApi? = null,
        localAdd: (word: String, folderId: String?) -> AddedWord?,
    ): VoiceAddResult {
        val trimmed = word.trim()
        if (trimmed.isEmpty()) return VoiceAddResult.Empty
        if (cards != null) {
            when (val result = cards.create(trimmed, folderId)) {
                is CardCreateResult.Created -> return VoiceAddResult.Created(result.card, posted = true)
                is CardCreateResult.Offline,
                is CardCreateResult.Failed -> {
                    val local = localAdd(trimmed, folderId) ?: return VoiceAddResult.Empty
                    return VoiceAddResult.Created(local.asCard(), posted = false, localFallback = true)
                }
            }
        }
        val local = localAdd(trimmed, folderId) ?: return VoiceAddResult.Empty
        return VoiceAddResult.Created(local.asCard(), posted = false)
    }

    private fun normalized(raw: String): String {
        val squeezed = raw.replace(Regex("\\s+"), " ").trim()
        return squeezed.trim('.', '?', '!', '¡', '¿', '…', ' ').trim()
    }
}

sealed class VoiceAddResult {
    data object Empty : VoiceAddResult()
    data class Created(
        val card: WordCard,
        val posted: Boolean,
        val localFallback: Boolean = false,
    ) : VoiceAddResult()
}

/**
 * Create a word card. Tests inject a fake. The live app may pass an HTTP client,
 * but unit tests never point at production.
 */
interface CardApi {
    fun create(word: String, folderId: String?): CardCreateResult
}

sealed class CardCreateResult {
    data class Created(val card: WordCard) : CardCreateResult()
    data object Offline : CardCreateResult()
    data class Failed(val message: String) : CardCreateResult()
}

class MemoryCardApi : CardApi {
    data class Post(val word: String, val folderId: String?)
    val posts = mutableListOf<Post>()
    var reachable: Boolean = true
    var failMessage: String? = null

    override fun create(word: String, folderId: String?): CardCreateResult {
        if (!reachable) return CardCreateResult.Offline
        failMessage?.let { return CardCreateResult.Failed(it) }
        val trimmed = word.trim()
        if (trimmed.isEmpty()) return CardCreateResult.Failed("empty")
        posts += Post(trimmed, folderId)
        val slug = BoardOverlays.slugify(trimmed)
        return CardCreateResult.Created(
            WordCard(word = trimmed, slug = slug, imageUrl = "/v1/cards/$slug/image", audioUrl = "/v1/cards/$slug/audio"),
        )
    }
}
