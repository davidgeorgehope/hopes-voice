package com.davidgeorgehope.hopesvoice.data

/** What to say, if anything, while a person is typing on the keyboard page. */
data class TypingSpeakSettings(
    val letters: Boolean = false,
    val words: Boolean = false,
    val sentences: Boolean = true,
    val punctuation: Boolean = false,
    val bigKeys: Boolean = true,
) {
    companion object {
        val DEFAULT = TypingSpeakSettings()
        val OFF = TypingSpeakSettings(
            letters = false,
            words = false,
            sentences = false,
            punctuation = false,
            bigKeys = true,
        )
    }
}

object TypingSpeak {
    val SENTENCE_ENDERS = setOf('.', '!', '?')

    fun punctuationName(addition: String): String? = when (addition) {
        "." -> "period"
        "," -> "comma"
        "?" -> "question mark"
        "!" -> "exclamation mark"
        "'", "’" -> "apostrophe"
        "-" -> "hyphen"
        ";" -> "semicolon"
        ":" -> "colon"
        else -> null
    }

    fun utterances(before: String, addition: String, settings: TypingSpeakSettings): List<String> {
        if (addition.isEmpty()) return emptyList()
        val out = mutableListOf<String>()
        if (settings.letters && addition.length == 1) {
            val ch = addition[0]
            if (ch.isLetterOrDigit()) out += ch.lowercaseChar().toString()
        }
        if (settings.punctuation) {
            punctuationName(addition)?.let { out += it }
        }
        val sentence = if (settings.sentences) sentenceJustCompleted(before, addition) else null
        if (settings.words && sentence == null) {
            wordJustCompleted(before, addition)?.let { out += it }
        }
        if (sentence != null) out += sentence
        return out
    }

    fun speech(before: String, addition: String, settings: TypingSpeakSettings): String? {
        val parts = utterances(before, addition, settings)
        if (parts.isEmpty()) return null
        return parts.joinToString(". ")
    }

    fun wordJustCompleted(before: String, addition: String): String? {
        if (!completesWord(addition)) return null
        val trimmed = before.trim()
        val raw = trimmed.split(Regex("\\s+")).lastOrNull() ?: return null
        val word = raw.trim { it in PUNCT_WITHOUT_APOSTROPHE }
        return word.ifEmpty { null }
    }

    fun sentenceJustCompleted(before: String, addition: String): String? {
        if (addition.length != 1 || addition[0] !in SENTENCE_ENDERS) return null
        val lastEnder = before.indexOfLast { it in SENTENCE_ENDERS }
        val start = if (lastEnder >= 0) lastEnder + 1 else 0
        val body = before.substring(start).trim()
        if (body.isEmpty()) return null
        return body + addition
    }

    private fun completesWord(addition: String): Boolean {
        if (addition.firstOrNull()?.isWhitespace() == true) return true
        if (addition.length == 1) {
            val ch = addition[0]
            if ((ch in PUNCTUATION_OR_SYMBOL) && ch != '\'' && ch != '’') return true
        }
        return false
    }

    private val PUNCT_WITHOUT_APOSTROPHE = ("""!"#$%&()*+,-./:;<=>?@[\]^_`{|}~""" + "¡¿").toSet()
    private val PUNCTUATION_OR_SYMBOL = PUNCT_WITHOUT_APOSTROPHE + setOf('\'', '’')
}

const val TYPED_SLUG_PREFIX = "typed:"

fun isTypedSlug(slug: String): Boolean = slug.startsWith(TYPED_SLUG_PREFIX)

object KeyboardPredictor {
    fun suggestions(text: String, boardWords: List<String>, limit: Int): List<String> {
        val prefix = text.trim().split(Regex("\\s+")).lastOrNull()?.lowercase().orEmpty()
        if (prefix.isEmpty()) return emptyList()
        val seen = mutableSetOf<String>()
        val out = mutableListOf<String>()
        for (word in boardWords) {
            val shown = word.trim()
            if (shown.isEmpty()) continue
            val key = shown.lowercase()
            if (key.startsWith(prefix) && key != prefix && seen.add(key)) {
                out += shown
                if (out.size >= limit) break
            }
        }
        return out
    }

    fun accept(suggestion: String, into: String): String {
        val trimmed = into.trimEnd()
        val lastSpace = trimmed.indexOfLast { it.isWhitespace() }
        val stem = if (lastSpace >= 0) trimmed.substring(0, lastSpace + 1) else ""
        return stem + suggestion
    }
}
