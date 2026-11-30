package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

/** One profile's syncable state. Wire format `bestwishes.sync/v1` (see docs/SYNC.md). */
data class SyncDoc(
    val format: String = FORMAT,
    val board: JsonValue? = null,
    val overlays: Overlays = Overlays(),
    val images: Map<String, String> = emptyMap(),
    val history: List<MessageHistoryItem>? = null,
) {
    data class Overlays(
        val hidden: List<String> = emptyList(),
        val comingSoon: List<String> = emptyList(),
        val order: Map<String, List<String>> = emptyMap(),
        val labels: Map<String, String> = emptyMap(),
        val positions: Map<String, Map<String, GridCoord>> = emptyMap(),
        val speak: Map<String, String> = emptyMap(),
        val styles: Map<String, CellStyle> = emptyMap(),
        val followUps: Map<String, ButtonFollowUp> = emptyMap(),
        val recordings: Map<String, String> = emptyMap(),
    )

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is SyncDoc) return false
        return overlays == other.overlays && images == other.images &&
            normalized(board) == normalized(other.board) && history == other.history
    }

    override fun hashCode(): Int {
        var result = overlays.hashCode()
        result = 31 * result + images.hashCode()
        result = 31 * result + (normalized(board)?.hashCode() ?: 0)
        result = 31 * result + (history?.hashCode() ?: 0)
        return result
    }

    companion object {
        const val FORMAT = "bestwishes.sync/v1"
        val EMPTY = SyncDoc()
        private val json = Json { ignoreUnknownKeys = true }

        fun merge(base: SyncDoc, local: SyncDoc, remote: SyncDoc): SyncDoc {
            val board = if (local.board != null && normalized(local.board) != normalized(base.board)) {
                local.board
            } else {
                remote.board ?: local.board
            }
            val positionKeys = base.overlays.positions.keys + local.overlays.positions.keys + remote.overlays.positions.keys
            val positions = mutableMapOf<String, Map<String, GridCoord>>()
            for (key in positionKeys) {
                val merged = mergeMap(
                    base.overlays.positions[key].orEmpty(),
                    local.overlays.positions[key].orEmpty(),
                    remote.overlays.positions[key].orEmpty(),
                )
                if (merged.isNotEmpty()) positions[key] = merged
            }
            return SyncDoc(
                board = board,
                overlays = Overlays(
                    hidden = mergeSet(base.overlays.hidden, local.overlays.hidden, remote.overlays.hidden),
                    comingSoon = mergeSet(base.overlays.comingSoon, local.overlays.comingSoon, remote.overlays.comingSoon),
                    order = mergeMap(base.overlays.order, local.overlays.order, remote.overlays.order),
                    labels = mergeMap(base.overlays.labels, local.overlays.labels, remote.overlays.labels),
                    positions = positions,
                    speak = mergeMap(base.overlays.speak, local.overlays.speak, remote.overlays.speak),
                    styles = mergeMap(base.overlays.styles, local.overlays.styles, remote.overlays.styles),
                    followUps = mergeMap(base.overlays.followUps, local.overlays.followUps, remote.overlays.followUps),
                    recordings = mergeMap(base.overlays.recordings, local.overlays.recordings, remote.overlays.recordings),
                ),
                images = mergeMap(base.images, local.images, remote.images),
                history = MessageHistory.merge(base.history, local.history, remote.history),
            )
        }

        fun <V> mergeMap(base: Map<String, V>, local: Map<String, V>, remote: Map<String, V>): Map<String, V> {
            val out = mutableMapOf<String, V>()
            for (key in base.keys + local.keys + remote.keys) {
                val value = if (local[key] != base[key]) local[key] else remote[key]
                if (value != null) out[key] = value
            }
            return out
        }

        fun mergeSet(base: List<String>, local: List<String>, remote: List<String>): List<String> {
            val b = base.toSet()
            val l = local.toSet()
            val r = remote.toSet()
            val out = ArrayList<String>()
            for (item in b + l + r) {
                val present = if (l.contains(item) != b.contains(item)) l.contains(item) else r.contains(item)
                if (present) out.add(item)
            }
            return out.sorted()
        }

        fun normalized(value: JsonValue?): JsonValue? = value?.normalized()

        fun encode(doc: SyncDoc): String = encodeObject(doc).toString()

        fun decode(text: String): SyncDoc = decodeElement(json.parseToJsonElement(text))

        fun decode(bytes: ByteArray): SyncDoc = decode(bytes.toString(Charsets.UTF_8))

        fun encodeObject(doc: SyncDoc): JsonObject {
            val contents = mutableMapOf<String, JsonElement>(
                "format" to JsonPrimitive(doc.format),
                "overlays" to encodeOverlays(doc.overlays),
                "images" to JsonObject(doc.images.mapValues { JsonPrimitive(it.value) }),
            )
            contents["board"] = doc.board?.toElement() ?: JsonNull
            doc.history?.let { contents["history"] = MessageHistory.encodeItems(it) }
            return JsonObject(contents)
        }

        fun decodeElement(raw: JsonElement): SyncDoc {
            val obj = raw.jsonObject
            return SyncDoc(
                format = obj["format"]?.jsonPrimitive?.contentOrNull ?: FORMAT,
                board = obj["board"]?.let { JsonValue.from(it) },
                overlays = decodeOverlays(obj["overlays"] as? JsonObject),
                images = (obj["images"] as? JsonObject)?.mapNotNull { (k, v) ->
                    v.jsonPrimitive.contentOrNull?.let { k to it }
                }?.toMap().orEmpty(),
                history = obj["history"]?.let { MessageHistory.decodeItems(it) },
            )
        }

        private fun encodeOverlays(value: Overlays): JsonObject {
            val positions = JsonObject(
                value.positions.mapValues { (_, cells) ->
                    JsonObject(cells.mapValues { (_, coord) ->
                        JsonObject(mapOf("row" to JsonPrimitive(coord.row), "col" to JsonPrimitive(coord.col)))
                    })
                },
            )
            val styles = JsonObject(
                value.styles.mapValues { (_, style) ->
                    JsonObject(
                        mapOf(
                            "backgroundHex" to JsonPrimitive(style.backgroundHex),
                            "borderHex" to JsonPrimitive(style.borderHex),
                        ),
                    )
                },
            )
            val followUps = JsonObject(value.followUps.mapValues { (_, f) -> followUpElement(f) })
            return JsonObject(
                mapOf(
                    "hidden" to JsonArray(value.hidden.map { JsonPrimitive(it) }),
                    "comingSoon" to JsonArray(value.comingSoon.map { JsonPrimitive(it) }),
                    "order" to JsonObject(value.order.mapValues { JsonArray(it.value.map { id -> JsonPrimitive(id) }) }),
                    "labels" to JsonObject(value.labels.mapValues { JsonPrimitive(it.value) }),
                    "positions" to positions,
                    "speak" to JsonObject(value.speak.mapValues { JsonPrimitive(it.value) }),
                    "styles" to styles,
                    "followUps" to followUps,
                    "recordings" to JsonObject(value.recordings.mapValues { JsonPrimitive(it.value) }),
                ),
            )
        }

        private fun followUpElement(value: ButtonFollowUp): JsonElement {
            val contents = mutableMapOf<String, JsonElement>()
            value.after?.let { contents["after"] = JsonPrimitive(it.encode()) }
            value.onHold?.let { contents["onHold"] = JsonPrimitive(it.encode()) }
            return JsonObject(contents)
        }

        private fun decodeOverlays(obj: JsonObject?): Overlays {
            if (obj == null) return Overlays()
            fun strings(key: String): List<String> =
                (obj[key] as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
            fun mapStrings(key: String): Map<String, String> =
                (obj[key] as? JsonObject)?.mapNotNull { (k, v) -> v.jsonPrimitive.contentOrNull?.let { k to it } }?.toMap().orEmpty()
            fun mapLists(key: String): Map<String, List<String>> =
                (obj[key] as? JsonObject)?.mapNotNull { (k, v) ->
                    (v as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull }?.let { k to it }
                }?.toMap().orEmpty()
            val positions = (obj["positions"] as? JsonObject)?.mapNotNull { (board, cells) ->
                val parsed = (cells as? JsonObject)?.mapNotNull { (id, coord) ->
                    val o = coord as? JsonObject ?: return@mapNotNull null
                    val row = o["row"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
                    val col = o["col"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
                    id to GridCoord(row, col)
                }?.toMap().orEmpty()
                if (parsed.isEmpty()) null else board to parsed
            }?.toMap().orEmpty()
            val styles = (obj["styles"] as? JsonObject)?.mapNotNull { (id, raw) ->
                val o = raw as? JsonObject ?: return@mapNotNull null
                val bg = o["backgroundHex"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                val border = o["borderHex"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                id to CellStyle(backgroundHex = bg, borderHex = border)
            }?.toMap().orEmpty()
            val followUps = (obj["followUps"] as? JsonObject)?.mapNotNull { (id, raw) ->
                val o = raw as? JsonObject ?: return@mapNotNull null
                val follow = ButtonFollowUp(
                    after = AfterWord.decode(o["after"]?.jsonPrimitive?.contentOrNull),
                    onHold = AfterWord.decode(o["onHold"]?.jsonPrimitive?.contentOrNull),
                )
                if (follow.isEmpty) null else id to follow
            }?.toMap().orEmpty()
            return Overlays(
                hidden = strings("hidden"),
                comingSoon = strings("comingSoon"),
                order = mapLists("order"),
                labels = mapStrings("labels"),
                positions = positions,
                speak = mapStrings("speak"),
                styles = styles,
                followUps = followUps,
                recordings = mapStrings("recordings"),
            )
        }
    }
}

data class GridCoord(val row: Int, val col: Int)

/**
 * A JSON value that can round-trip through the sync server. Integer-valued doubles
 * equal ints so a server rewrite is not treated as an edit.
 */
sealed class JsonValue {
    data object Null : JsonValue()
    data class Bool(val value: Boolean) : JsonValue()
    data class IntNum(val value: Int) : JsonValue()
    data class LongNum(val value: Long) : JsonValue()
    data class DoubleNum(val value: Double) : JsonValue()
    data class Text(val value: String) : JsonValue()
    data class Arr(val items: List<JsonValue>) : JsonValue()
    data class Obj(val items: Map<String, JsonValue>) : JsonValue()

    fun normalized(): JsonValue = when (this) {
        is DoubleNum -> {
            val d = value
            if (d.isFinite() && d == kotlin.math.round(d) && kotlin.math.abs(d) < 1e15) IntNum(d.toInt()) else this
        }
        is Arr -> Arr(items.map { it.normalized() })
        is Obj -> Obj(items.mapValues { it.value.normalized() })
        else -> this
    }

    fun toElement(): JsonElement = when (this) {
        Null -> JsonNull
        is Bool -> JsonPrimitive(value)
        is IntNum -> JsonPrimitive(value)
        is LongNum -> JsonPrimitive(value)
        is DoubleNum -> JsonPrimitive(value)
        is Text -> JsonPrimitive(value)
        is Arr -> JsonArray(items.map { it.toElement() })
        is Obj -> JsonObject(items.mapValues { it.value.toElement() })
    }

    companion object {
        fun from(element: JsonElement): JsonValue? {
            if (element is JsonNull) return Null
            if (element is JsonPrimitive) {
                element.booleanOrNull?.let { return Bool(it) }
                if (!element.isString) {
                    element.intOrNull?.let { return IntNum(it) }
                    element.longOrNull?.let { return LongNum(it) }
                    element.doubleOrNull?.let { return DoubleNum(it) }
                }
                return Text(element.content)
            }
            if (element is JsonArray) return Arr(element.map { from(it) ?: Null })
            if (element is JsonObject) return Obj(element.mapValues { from(it.value) ?: Null })
            return null
        }
    }
}
