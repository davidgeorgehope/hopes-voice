package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.File
import java.util.Calendar
import java.util.UUID

/** One spoken sentence: the words in order, with the time they were said. */
data class MessageHistoryItem(
    val id: String = UUID.randomUUID().toString(),
    val spokenAtMs: Long,
    val parts: List<Part>,
) {
    data class Part(val slug: String, val text: String)

    val displayText: String
        get() = parts.map { it.text }.filter { it.isNotEmpty() }.joinToString(" ")
}

enum class MessageHistoryGroup {
    TODAY,
    YESTERDAY,
    EARLIER,
    ;

    val title: String
        get() = when (this) {
            TODAY -> "Today"
            YESTERDAY -> "Yesterday"
            EARLIER -> "Earlier"
        }
}

data class MessageHistorySection(
    val group: MessageHistoryGroup,
    val items: List<MessageHistoryItem>,
)

object MessageHistory {
    /** Cap so a cheap tablet does not keep years of rows. */
    const val CAP = 200

    fun sanitized(items: List<MessageHistoryItem>): List<MessageHistoryItem> {
        val seen = mutableSetOf<String>()
        val result = ArrayList<MessageHistoryItem>()
        for (item in items.sortedByDescending { it.spokenAtMs }) {
            if (item.parts.isEmpty()) continue
            if (!seen.add(item.id)) continue
            result.add(item)
            if (result.size == CAP) break
        }
        return result
    }

    fun groupFor(spokenAtMs: Long, nowMs: Long, calendar: Calendar = Calendar.getInstance()): MessageHistoryGroup {
        if (sameDay(spokenAtMs, nowMs, calendar)) return MessageHistoryGroup.TODAY
        val yesterday = Calendar.getInstance().apply {
            timeInMillis = nowMs
            add(Calendar.DAY_OF_YEAR, -1)
        }
        if (sameDay(spokenAtMs, yesterday.timeInMillis, calendar)) return MessageHistoryGroup.YESTERDAY
        return MessageHistoryGroup.EARLIER
    }

    fun grouped(
        items: List<MessageHistoryItem>,
        nowMs: Long,
        calendar: Calendar = Calendar.getInstance(),
    ): List<MessageHistorySection> {
        val buckets = LinkedHashMap<MessageHistoryGroup, MutableList<MessageHistoryItem>>()
        for (item in sanitized(items)) {
            val group = groupFor(item.spokenAtMs, nowMs, calendar)
            buckets.getOrPut(group) { mutableListOf() }.add(item)
        }
        return listOf(MessageHistoryGroup.TODAY, MessageHistoryGroup.YESTERDAY, MessageHistoryGroup.EARLIER)
            .mapNotNull { group ->
                val rows = buckets[group].orEmpty()
                if (rows.isEmpty()) null else MessageHistorySection(group, rows)
            }
    }

    private fun sameDay(aMs: Long, bMs: Long, calendar: Calendar): Boolean {
        val a = calendar.clone() as Calendar
        a.timeInMillis = aMs
        val b = calendar.clone() as Calendar
        b.timeInMillis = bMs
        return a.get(Calendar.YEAR) == b.get(Calendar.YEAR) &&
            a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)
    }
}

interface MessageHistoryStore {
    fun read(): List<MessageHistoryItem>
    fun write(items: List<MessageHistoryItem>)
}

class MemoryMessageHistoryStore(
    initial: List<MessageHistoryItem> = emptyList(),
) : MessageHistoryStore {
    private var items: List<MessageHistoryItem> = MessageHistory.sanitized(initial)
    override fun read(): List<MessageHistoryItem> = items
    override fun write(items: List<MessageHistoryItem>) {
        this.items = MessageHistory.sanitized(items)
    }
}

class FileMessageHistoryStore(private val file: File) : MessageHistoryStore {
    override fun read(): List<MessageHistoryItem> {
        if (!file.isFile) return emptyList()
        return MessageHistory.sanitized(decode(file.readText()))
    }

    override fun write(items: List<MessageHistoryItem>) {
        file.parentFile?.mkdirs()
        file.writeText(encode(MessageHistory.sanitized(items)))
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun encode(items: List<MessageHistoryItem>): String {
            val array = JsonArray(
                items.map { item ->
                    JsonObject(
                        mapOf(
                            "id" to JsonPrimitive(item.id),
                            "spokenAtMs" to JsonPrimitive(item.spokenAtMs),
                            "parts" to JsonArray(
                                item.parts.map { part ->
                                    JsonObject(
                                        mapOf(
                                            "slug" to JsonPrimitive(part.slug),
                                            "text" to JsonPrimitive(part.text),
                                        ),
                                    )
                                },
                            ),
                        ),
                    )
                },
            )
            return JsonObject(mapOf("items" to array)).toString()
        }

        fun decode(text: String): List<MessageHistoryItem> {
            val root = try {
                json.parseToJsonElement(text).jsonObject
            } catch (_: Exception) {
                return emptyList()
            }
            val array = root["items"]?.jsonArray ?: return emptyList()
            return array.mapNotNull { el ->
                val obj = el as? JsonObject ?: return@mapNotNull null
                val id = obj["id"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                val at = obj["spokenAtMs"]?.jsonPrimitive?.longOrNull ?: return@mapNotNull null
                val parts = obj["parts"]?.jsonArray?.mapNotNull { partEl ->
                    val part = partEl as? JsonObject ?: return@mapNotNull null
                    val slug = part["slug"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                    val spoken = part["text"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                    MessageHistoryItem.Part(slug = slug, text = spoken)
                }.orEmpty()
                MessageHistoryItem(id = id, spokenAtMs = at, parts = parts)
            }
        }
    }
}
