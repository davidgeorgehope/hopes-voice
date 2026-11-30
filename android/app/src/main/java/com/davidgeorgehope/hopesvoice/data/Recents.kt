package com.davidgeorgehope.hopesvoice.data

import com.davidgeorgehope.hopesvoice.board.CoreWords
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

/**
 * Quick-access recent words: most recent first, unique, never a core-row word, capped at six.
 * Folder taps and typed text do not count. Speak of a sentence records its non-core words
 * last-to-first. Clearing the message bar does not forget Recents.
 */
object Recents {
    const val LIMIT = 6

    fun isCoreSlug(slug: String): Boolean {
        val raw = slug.trim().lowercase()
        if (raw.isEmpty()) return false
        if (raw.startsWith(CoreWords.SLUG_PREFIX)) return true
        return CoreWords.WORDS.any { it.lowercase() == raw }
    }

    fun sanitized(slugs: List<String>): List<String> {
        val seen = LinkedHashSet<String>()
        for (slug in slugs) {
            val value = slug.trim()
            if (value.isEmpty() || isCoreSlug(value) || isTypedSlug(value)) continue
            if (!seen.add(value)) continue
            if (seen.size == LIMIT) break
        }
        return seen.toList()
    }

    fun record(existing: List<String>, slugs: List<String>): List<String> {
        var next = existing.toMutableList()
        for (slug in slugs) {
            val value = slug.trim()
            if (value.isEmpty()) continue
            next.removeAll { it == value }
            next.add(0, value)
        }
        return sanitized(next)
    }
}

interface RecentsStore {
    fun read(): List<String>
    fun write(slugs: List<String>)
}

class MemoryRecentsStore(initial: List<String> = emptyList()) : RecentsStore {
    private var slugs: List<String> = Recents.sanitized(initial)
    override fun read(): List<String> = slugs
    override fun write(slugs: List<String>) {
        this.slugs = Recents.sanitized(slugs)
    }
}

class FileRecentsStore(private val file: File) : RecentsStore {
    override fun read(): List<String> {
        if (!file.isFile) return emptyList()
        return Recents.sanitized(decode(file.readText()))
    }

    override fun write(slugs: List<String>) {
        val clean = Recents.sanitized(slugs)
        file.parentFile?.mkdirs()
        file.writeText(encode(clean))
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun encode(slugs: List<String>): String =
            JsonArray(Recents.sanitized(slugs).map { JsonPrimitive(it) }).toString()

        fun decode(text: String): List<String> = try {
            json.parseToJsonElement(text).jsonArray.mapNotNull { it.jsonPrimitive.contentOrNull }
        } catch (_: Exception) {
            emptyList()
        }
    }
}
