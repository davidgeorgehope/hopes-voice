package com.davidgeorgehope.hopesvoice.data

/**
 * Part of speech for Fitzgerald-key coloring. Colors are our own fills or
 * rims on our own cells. Names and default hex values match iOS `WordClass`.
 */
enum class WordClass(val title: String, val defaultHex: String) {
    PRONOUN("People / pronoun", "FFE599"),
    VERB("Action (verb)", "93C47D"),
    ADJECTIVE("Describing", "6FA8DC"),
    NOUN("Thing (noun)", "FFD966"),
    SOCIAL("Social", "F4CCCC"),
    QUESTION("Question", "B4A7D6"),
    PREPOSITION("Little word", "D9D2E9"),
    NEGATION("No / not", "EA9999"),
    MISC("Other", "FFFFFF"),
    ;

    val importName: String
        get() = name.lowercase()

    companion object {
        const val FITZGERALD_SCHEME = "fitzgerald"

        fun fromImportName(raw: String?): WordClass? {
            val key = raw?.trim()?.lowercase().orEmpty()
            if (key.isEmpty()) return null
            return when (key) {
                "pronoun", "people", "person", "name" -> PRONOUN
                "verb", "action" -> VERB
                "adjective", "adj", "adverb", "describe", "describing" -> ADJECTIVE
                "noun", "thing", "place" -> NOUN
                "social", "interjection", "greeting", "expression" -> SOCIAL
                "question", "wh" -> QUESTION
                "preposition", "prep", "conjunction", "determiner", "article" -> PREPOSITION
                "negation", "negative", "not" -> NEGATION
                "misc", "other" -> MISC
                else -> null
            }
        }

        /** Best guess for a word on the default board. Unknown words are things (nouns). */
        fun guess(forWord: String): WordClass {
            val key = forWord.trim().lowercase()
            LEXICON[key]?.let { return it }
            if (key.startsWith("i want") || key.startsWith("i need")) return VERB
            return NOUN
        }

        fun stripHash(raw: String?): String? {
            val value = raw?.trim()?.trimStart('#')?.uppercase().orEmpty()
            if (value.isEmpty()) return null
            if (value.length == 6 && value.all { it in "0123456789ABCDEF" }) return value
            return null
        }

        private fun add(map: MutableMap<String, WordClass>, words: List<String>, cls: WordClass) {
            words.forEach { map[it] = cls }
        }

        private val LEXICON: Map<String, WordClass> = buildMap {
            add(this, listOf("i", "me", "my", "mine", "you", "your", "he", "she", "him", "her", "it", "we", "us",
                "they", "them", "mommy", "mom", "mama", "daddy", "dad", "papa", "teacher", "friend",
                "baby", "brother", "sister", "grandma", "grandpa", "nana"), PRONOUN)
            add(this, listOf("want", "go", "help", "eat", "drink", "play", "like", "see", "look", "open", "make",
                "get", "put", "turn", "come", "give", "do", "read", "show", "stop it", "sleep", "wash",
                "sit", "stand", "walk", "run", "jump", "listen", "watch", "feel", "have", "need",
                "love", "finish", "wait", "push", "pull", "throw", "catch", "draw", "sing", "dance",
                "tickle", "hug", "kiss", "swing", "climb", "ride", "say", "tell", "think", "know"), VERB)
            add(this, listOf("more", "big", "little", "small", "hot", "cold", "happy", "sad", "mad", "angry",
                "good", "bad", "all done", "done", "fast", "slow", "loud", "quiet", "wet", "dry",
                "dirty", "clean", "hungry", "thirsty", "tired", "sick", "hurt", "scared", "silly",
                "same", "different", "again", "too", "very", "now", "later", "here", "there",
                "red", "blue", "green", "yellow", "orange", "purple", "pink", "black", "white"), ADJECTIVE)
            add(this, listOf("yes", "please", "thank you", "thanks", "hi", "hello", "bye", "goodbye", "sorry",
                "okay", "ok", "uh oh", "wow", "excuse me", "my turn", "your turn"), SOCIAL)
            add(this, listOf("what", "where", "who", "when", "why", "how", "which"), QUESTION)
            add(this, listOf("in", "on", "off", "up", "down", "out", "under", "over", "to", "with", "for",
                "and", "the", "a", "an", "of", "at", "from", "this", "that", "some"), PREPOSITION)
            add(this, listOf("no", "not", "don't", "stop", "can't", "won't", "never"), NEGATION)
        }
    }
}

data class CellStyle(
    val backgroundHex: String,
    val borderHex: String,
) {
    companion object {
        val DEFAULT = CellStyle(backgroundHex = "FCFCF7", borderHex = "1C1A17")
    }
}

enum class ColorMode {
    BORDER,
    FILL,
    CUSTOM,
    ;

    fun encode(): String = name.lowercase()

    companion object {
        fun decode(raw: String?): ColorMode = when (raw?.trim()?.lowercase()) {
            "border" -> BORDER
            "fill" -> FILL
            else -> CUSTOM
        }
    }
}

data class ColorSettings(
    val scheme: String = WordClass.FITZGERALD_SCHEME,
    val mode: ColorMode = ColorMode.BORDER,
    val colors: Map<String, String> = emptyMap(),
    val styles: Map<String, CellStyle> = emptyMap(),
) {
    val usesFitzgerald: Boolean get() = scheme == WordClass.FITZGERALD_SCHEME

    fun styleFor(slug: String, label: String, pos: String? = null, isWord: Boolean = true): CellStyle {
        styles[slug]?.let { return it }
        if (!usesFitzgerald || !isWord) return CellStyle.DEFAULT
        val wordClass = WordClass.fromImportName(pos) ?: WordClass.guess(label)
        val fill = WordClass.stripHash(colors[pos ?: ""])
            ?: WordClass.stripHash(colors[wordClass.importName])
            ?: wordClass.defaultHex
        return when (mode) {
            ColorMode.BORDER -> CellStyle(backgroundHex = "FFFFFF", borderHex = fill)
            ColorMode.FILL -> CellStyle(backgroundHex = fill, borderHex = CellStyle.DEFAULT.borderHex)
            ColorMode.CUSTOM -> CellStyle.DEFAULT
        }
    }

    fun styleForImportCell(cell: BoardImportCell): CellStyle {
        styles[cell.id]?.let { return it }
        val explicitBg = WordClass.stripHash(cell.bg)
        val border = WordClass.stripHash(cell.border) ?: CellStyle.DEFAULT.borderHex
        var writtenBg = explicitBg ?: CellStyle.DEFAULT.backgroundHex
        if (usesFitzgerald && cell.bg == null && (cell.type == "word" || cell.type == "action")) {
            val wordClass = WordClass.fromImportName(cell.pos) ?: WordClass.guess(cell.label)
            writtenBg = WordClass.stripHash(colors[cell.pos ?: ""])
                ?: WordClass.stripHash(colors[wordClass.importName])
                ?: wordClass.defaultHex
        }
        return when (mode) {
            ColorMode.BORDER -> {
                val bg = if (writtenBg == "FFFFFF" || writtenBg == "FCFCF7") "FFFFFF" else writtenBg
                // PECS look: if no explicit fill, put the Fitzgerald color on the rim.
                if (explicitBg == null && usesFitzgerald && (cell.type == "word" || cell.type == "action")) {
                    val wordClass = WordClass.fromImportName(cell.pos) ?: WordClass.guess(cell.label)
                    val fill = WordClass.stripHash(colors[cell.pos ?: ""])
                        ?: WordClass.stripHash(colors[wordClass.importName])
                        ?: wordClass.defaultHex
                    CellStyle(backgroundHex = "FFFFFF", borderHex = WordClass.stripHash(cell.border) ?: fill)
                } else {
                    CellStyle(backgroundHex = bg, borderHex = border)
                }
            }
            ColorMode.FILL, ColorMode.CUSTOM -> CellStyle(backgroundHex = writtenBg, borderHex = border)
        }
    }

    companion object {
        val DEFAULT = ColorSettings()
    }
}

enum class ButtonContentMode {
    PICTURE_AND_WORD,
    PICTURE_ONLY,
    WORD_ONLY,
    ;

    val showsPicture: Boolean get() = this != WORD_ONLY
    val showsWord: Boolean get() = this != PICTURE_ONLY
    fun encode(): String = when (this) {
        PICTURE_AND_WORD -> "pictureAndWord"
        PICTURE_ONLY -> "pictureOnly"
        WORD_ONLY -> "wordOnly"
    }

    companion object {
        fun decode(raw: String?): ButtonContentMode = when (raw) {
            "pictureOnly" -> PICTURE_ONLY
            "wordOnly" -> WORD_ONLY
            else -> PICTURE_AND_WORD
        }
    }
}

enum class ButtonTextSize(val scale: Float) {
    SMALL(0.85f),
    MEDIUM(1.0f),
    LARGE(1.28f),
    ;

    fun encode(): String = name.lowercase()

    companion object {
        fun decode(raw: String?): ButtonTextSize = when (raw) {
            "small" -> SMALL
            "large" -> LARGE
            else -> MEDIUM
        }
    }
}

data class ButtonDisplay(
    val content: ButtonContentMode = ButtonContentMode.PICTURE_AND_WORD,
    val wordAbovePicture: Boolean = false,
    val textSize: ButtonTextSize = ButtonTextSize.MEDIUM,
) {
    companion object {
        val DEFAULT = ButtonDisplay()
    }
}

/**
 * A caregiver's own colors for each word type (#1), kept in [ColorSettings.colors] under the word type's name.
 * A word type without an entry uses its standard color. Same rules as iOS `WordTypeColors`; shared cases in
 * tests/shared/cases/word-type-colors.json.
 */
object WordTypeColors {
    /** The color a word type shows: the caregiver's pick, or the standard one. */
    fun hex(wordClass: WordClass, colors: Map<String, String>): String =
        WordClass.stripHash(colors[wordClass.importName]) ?: wordClass.defaultHex

    /** Colors with one word type changed. Picking the standard color drops the entry; text that is not a color changes nothing. */
    fun setting(raw: String, wordClass: WordClass, colors: Map<String, String>): Map<String, String> {
        val hex = WordClass.stripHash(raw) ?: return colors
        return if (hex == wordClass.defaultHex) colors - wordClass.importName else colors + (wordClass.importName to hex)
    }

    fun hasCustomColors(colors: Map<String, String>): Boolean = WordClass.entries.any { colors.containsKey(it.importName) }

    /** Back to the standard word type colors. Other entries are left alone. */
    fun standard(colors: Map<String, String>): Map<String, String> =
        colors.filterKeys { key -> WordClass.entries.none { it.importName == key } }

    /** Colors offered for each word type in Settings: the standard key, then a few clear extras. */
    val PALETTE: List<String> = WordClass.entries.map { it.defaultHex }.distinct() +
        listOf("E06666", "F6B26B", "76A5AF", "8E7CC3", "C27BA0", "B7B7B7")
}
