package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

/** Saved sentences a child can say with one tap (#164). Kept per profile, newest first. Same rules as iOS QuickPhrases. */
data class QuickPhrases(val phrases: List<String>) {
    /** Adds a phrase at the top. Blank text and repeats (any case) are ignored. Returns the phrases and whether it was added. */
    fun add(text: String): Pair<QuickPhrases, Boolean> {
        val phrase = clean(text)
        if (phrase.isEmpty() || phrases.any { it.equals(phrase, ignoreCase = true) }) return this to false
        return QuickPhrases(listOf(phrase) + phrases) to true
    }

    fun remove(phrase: String): QuickPhrases = QuickPhrases(phrases.filter { it != phrase })

    companion object {
        const val SLUG_PREFIX = "phrase:"

        /** What a new profile starts with: short, everyday, easy to change. */
        val STARTERS = QuickPhrases(
            listOf("I need help", "I want more", "I'm all done", "Yes", "No", "Thank you", "I need a break", "I don't like that"),
        )

        /** One space between words, no space at the ends. */
        fun clean(text: String): String = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")

        /**
         * Buttons whose pictures show a phrase, in word order: "I want more" → I, want, more. Two-word buttons
         * ("thank you") win over single words; "I'm" uses I and "don't" uses not. Each picture once.
         */
        fun pictureCards(phrase: String, lookup: (String) -> WordCard?): List<WordCard> {
            val words = mutableListOf<String>()
            for (raw in phrase.lowercase().split(Regex("\\s+"))) {
                val token = raw.replace('’', '\'').trim { !(it.isLetter() || it == '\'') }
                if (token.isEmpty()) continue
                if (token.endsWith("n't")) {
                    when (val stem = token.dropLast(3)) {
                        "ca" -> words.add("can")
                        "do", "does", "did", "wo", "" -> Unit
                        else -> words.add(stem)
                    }
                    words.add("not")
                } else if ('\'' in token) {
                    words.add(token.substringBefore('\''))
                } else {
                    words.add(token)
                }
            }
            val cards = mutableListOf<WordCard>()
            var i = 0
            while (i < words.size) {
                val pair = if (i + 1 < words.size) lookup(words[i] + " " + words[i + 1]) else null
                if (pair != null) {
                    cards.add(pair); i += 2
                } else {
                    lookup(words[i])?.let { card -> if (cards.none { it.slug == card.slug }) cards.add(card) }
                    i += 1
                }
            }
            return cards
        }
    }
}

interface QuickPhrasesStore {
    fun read(): QuickPhrases
    fun write(value: QuickPhrases)
}

class MemoryQuickPhrasesStore(private var value: QuickPhrases = QuickPhrases.STARTERS) : QuickPhrasesStore {
    override fun read(): QuickPhrases = value
    override fun write(value: QuickPhrases) { this.value = value }
}

/** phrases.json in the profile's folder; a profile without one starts from [QuickPhrases.STARTERS]. */
class FileQuickPhrasesStore(private val file: File) : QuickPhrasesStore {
    override fun read(): QuickPhrases {
        if (!file.isFile) return QuickPhrases.STARTERS
        return try {
            val arr = Json.parseToJsonElement(file.readText()).jsonObject["phrases"] as? JsonArray ?: return QuickPhrases.STARTERS
            QuickPhrases(arr.mapNotNull { it.jsonPrimitive.contentOrNull })
        } catch (_: Exception) {
            QuickPhrases.STARTERS
        }
    }

    override fun write(value: QuickPhrases) {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(JsonObject(mapOf("phrases" to JsonArray(value.phrases.map { JsonPrimitive(it) }))).toString())
        if (file.exists()) file.delete()
        tmp.renameTo(file)
    }
}
