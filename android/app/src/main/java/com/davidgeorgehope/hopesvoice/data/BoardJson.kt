package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Lenient decoder for CONTRACT board JSON, including older nested wrappers. */
object BoardJson {
    val json: Json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        explicitNulls = false
    }

    fun decodeBoard(text: String): BoardResponse {
        val root = json.parseToJsonElement(text).jsonObject
        val items = root["items"].asObjectList().map { decodeItem(it) }
        val folderId = root.stringOrNull("folder_id")
        val count = root["count"]?.jsonPrimitive?.intOrNull ?: items.size
        return BoardResponse(items = items, folderId = folderId, count = count)
    }

    fun decodeItem(text: String): BoardPayloadItem =
        decodeItem(json.parseToJsonElement(text).jsonObject)

    internal fun decodeItem(raw: JsonObject): BoardPayloadItem {
        val container = unwrap(raw)
        val kind = when (container.stringOrNull("kind")?.lowercase()) {
            "folder" -> BoardItemKind.FOLDER
            else -> BoardItemKind.WORD
        }
        val slug = container.stringOrNull("slug")
            ?: throw IllegalArgumentException("board item is missing slug")
        val name = container.stringOrNull("name")
        val word = container.stringOrNull("word") ?: name ?: slug
        return BoardPayloadItem(
            kind = kind,
            slug = slug,
            word = word,
            imageUrl = container.stringOrNull("image_url").orEmpty(),
            audioUrl = container.stringOrNull("audio_url"),
            folderId = container.stringOrNull("folder_id"),
            children = container["children"].asStringList(),
            name = name,
            createdAt = container.stringOrNull("created_at"),
        )
    }

    private fun unwrap(raw: JsonObject): JsonObject {
        for (key in listOf("folder", "item", "card")) {
            val nested = raw[key] as? JsonObject
            if (nested != null) return nested
        }
        return raw
    }

    private fun JsonObject.stringOrNull(key: String): String? {
        val value = this[key] ?: return null
        if (value is JsonNull) return null
        return value.jsonPrimitive.contentOrNull
    }

    private fun JsonElement?.asObjectList(): List<JsonObject> {
        val array = this as? JsonArray ?: return emptyList()
        return array.map { it.jsonObject }
    }

    private fun JsonElement?.asStringList(): List<String>? {
        val array = this as? JsonArray ?: return null
        return array.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
    }
}
