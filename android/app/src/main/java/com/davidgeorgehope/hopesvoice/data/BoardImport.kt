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

const val BOARD_IMPORT_FORMAT = "bestwishes.board/v1"

data class BoardImportDocument(
    val format: String,
    val source: String? = null,
    val profile: BoardImportProfile,
    val boards: List<BoardImportBoard>,
    val extra: Map<String, JsonElement> = emptyMap(),
)

data class BoardImportProfile(
    val displayName: String? = null,
    val homeBoard: String,
    val grid: BoardImportGrid,
    val voice: BoardImportVoice = BoardImportVoice.DEFAULT,
    val messageBar: BoardImportMessageBar = BoardImportMessageBar.DEFAULT,
    val folderBehavior: BoardImportFolderBehavior = BoardImportFolderBehavior.DEFAULT,
    val colorScheme: String = WordClass.FITZGERALD_SCHEME,
    val colors: Map<String, String> = emptyMap(),
    val coreRow: List<String> = emptyList(),
    val background: String? = null,
    val colorMode: String? = null,
    val extra: Map<String, JsonElement> = emptyMap(),
)

data class BoardImportGrid(val rows: Int, val cols: Int)

data class BoardImportVoice(
    val engine: String = "system",
    val voiceId: String = "",
    val rate: Double = 1.0,
    val pitch: Double = 1.0,
    /** Buttons speak with the device voice instead of their recorded clip; null keeps the profile's choice (#172). */
    val buttonsUseDeviceVoice: Boolean? = null,
) {
    companion object {
        val DEFAULT = BoardImportVoice()
    }
}

data class BoardImportMessageBar(
    val enabled: Boolean = true,
    val speakOnTap: Boolean = true,
    val speakOnBarTap: Boolean = true,
    val clearAfterSpeak: Boolean = false,
    val style: String? = null,
    val background: String? = null,
    val textAboveImage: Boolean? = null,
    val deleteLast: Boolean? = null,
) {
    companion object {
        val DEFAULT = BoardImportMessageBar()
    }
}

data class BoardImportFolderBehavior(
    val returnHomeAfterSelection: Boolean = false,
    val addFolderWordToBar: Boolean? = null,
) {
    companion object {
        val DEFAULT = BoardImportFolderBehavior()
    }
}

data class BoardImportBoard(
    val id: String,
    val title: String,
    val rows: Int? = null,
    val cols: Int? = null,
    val cells: List<BoardImportCell> = emptyList(),
    val extra: Map<String, JsonElement> = emptyMap(),
)

data class BoardImportCell(
    val id: String,
    val row: Int,
    val col: Int,
    val type: String,
    val label: String,
    val speak: String? = null,
    val pos: String? = null,
    val bg: String? = null,
    val border: String? = null,
    val image: BoardImportImage? = null,
    val target: String? = null,
    val action: String? = null,
    val addToMessage: Boolean? = null,
    val hidden: Boolean = false,
    val extra: Map<String, JsonElement> = emptyMap(),
)

data class BoardImportImage(
    val source: String,
    val prompt: String? = null,
    val path: String? = null,
)

data class BoardImportReport(val errors: List<String>) {
    val isValid: Boolean get() = errors.isEmpty()
    companion object { val OK = BoardImportReport(emptyList()) }
}

class BoardImportException(val errors: List<String>) : Exception(errors.joinToString("\n"))

object BoardImport {
    val ALLOWED_TYPES = setOf("word", "folder", "action")
    val ALLOWED_ACTIONS = setOf("back", "home", "clear", "delete-last", "speak-bar")
    val ALLOWED_IMAGE_SOURCES = setOf("generate", "file", "none")
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    fun decode(text: String): BoardImportDocument {
        val element = try {
            json.parseToJsonElement(text)
        } catch (_: Exception) {
            throw BoardImportException(listOf("That file is not valid JSON."))
        }
        val obj = element as? JsonObject ?: throw BoardImportException(listOf("That file is not valid JSON."))
        return parseDocument(obj)
    }

    fun decode(bytes: ByteArray): BoardImportDocument = decode(bytes.toString(Charsets.UTF_8))

    fun validate(document: BoardImportDocument): BoardImportReport {
        val errors = mutableListOf<String>()
        if (document.format != BOARD_IMPORT_FORMAT) {
            errors += "format must be “$BOARD_IMPORT_FORMAT” (got “${document.format}”)."
        }
        if (document.profile.homeBoard.isEmpty()) errors += "profile.homeBoard is required."
        if (document.profile.grid.rows < 1) errors += "profile.grid.rows must be at least 1."
        if (document.profile.grid.cols < 1) errors += "profile.grid.cols must be at least 1."
        if (document.boards.isEmpty()) errors += "boards must contain at least one board."

        val boardIds = linkedSetOf<String>()
        for (board in document.boards) {
            if (board.id.isEmpty()) {
                errors += "A board is missing an id."
                continue
            }
            if (!boardIds.add(board.id)) errors += "Duplicate board id “${board.id}”."
        }
        if (document.profile.homeBoard.isNotEmpty() && document.profile.homeBoard !in boardIds) {
            errors += "profile.homeBoard “${document.profile.homeBoard}” does not match any board id."
        }

        val cellIds = mutableSetOf<String>()
        for (board in document.boards) {
            val rows = board.rows ?: document.profile.grid.rows
            val cols = board.cols ?: document.profile.grid.cols
            if (rows < 1 || cols < 1) {
                errors += "Board “${board.id}” has an invalid grid size (${rows}×${cols})."
            }
            val positions = mutableSetOf<Pair<Int, Int>>()
            for (cell in board.cells) {
                if (cell.id.isEmpty()) {
                    errors += "Board “${board.id}” has a cell with no id."
                } else if (!cellIds.add(cell.id)) {
                    errors += "Duplicate cell id “${cell.id}”."
                }
                if (cell.row < 0 || cell.col < 0 || cell.row >= rows || cell.col >= cols) {
                    errors += "Cell “${cell.id}” at ${cell.row},${cell.col} does not fit board “${board.id}” (${rows}×${cols})."
                }
                if (!positions.add(cell.row to cell.col)) {
                    errors += "Board “${board.id}” has two cells at row ${cell.row}, column ${cell.col}."
                }
                if (cell.type !in ALLOWED_TYPES) {
                    errors += "Cell “${cell.id}” has unknown type “${cell.type}”."
                }
                if (cell.type == "folder") {
                    val target = cell.target?.trim().orEmpty()
                    if (target.isEmpty()) errors += "Folder cell “${cell.id}” is missing a target."
                    else if (target !in boardIds) errors += "Cell “${cell.id}” targets missing board “$target”."
                }
                if (cell.type == "action") {
                    val action = cell.action?.trim().orEmpty()
                    if (action.isEmpty()) errors += "Action cell “${cell.id}” is missing an action."
                    else if (action !in ALLOWED_ACTIONS) errors += "Cell “${cell.id}” has unknown action “$action”."
                }
                val image = cell.image
                if (image != null && image.source !in ALLOWED_IMAGE_SOURCES) {
                    errors += "Cell “${cell.id}” has unknown image.source “${image.source}”."
                }
                if (image?.source == "file" && image.path?.trim().isNullOrEmpty()) {
                    errors += "Cell “${cell.id}” has image.source “file” but no path."
                }
            }
        }
        return BoardImportReport(errors)
    }

    fun decodeAndValidate(text: String): BoardImportDocument {
        val document = decode(text)
        val report = validate(document)
        if (!report.isValid) throw BoardImportException(report.errors)
        return document
    }

    fun encode(document: BoardImportDocument): String {
        return encodeDocument(document).toString()
    }

    fun folderAddsToMessage(cell: BoardImportCell, behavior: BoardImportFolderBehavior): Boolean {
        cell.addToMessage?.let { return it }
        behavior.addFolderWordToBar?.let { return it }
        if (!cell.speak.isNullOrBlank()) return true
        for (key in listOf("sourceWordClass", "p2gWordClass")) {
            if (cell.extra[key] != null && cell.extra[key] !is JsonNull) return true
        }
        return false
    }

    fun wordAddsToMessage(cell: BoardImportCell): Boolean = cell.addToMessage ?: true

    private val documentKnown = setOf("format", "source", "profile", "boards", "extra")
    private val profileKnown = setOf(
        "displayName", "homeBoard", "grid", "voice", "messageBar", "folderBehavior",
        "colorScheme", "colors", "coreRow", "background", "colorMode", "extra",
    )
    private val boardKnown = setOf("id", "title", "rows", "cols", "cells", "extra")
    private val cellKnown = setOf(
        "id", "row", "col", "type", "label", "speak", "pos", "bg", "border",
        "image", "target", "action", "addToMessage", "hidden", "extra",
    )

    private fun parseDocument(obj: JsonObject): BoardImportDocument {
        val profileObj = obj["profile"] as? JsonObject ?: JsonObject(emptyMap())
        val boards = (obj["boards"] as? JsonArray)?.mapNotNull { it as? JsonObject }?.map { parseBoard(it) }.orEmpty()
        return BoardImportDocument(
            format = obj.str("format") ?: "",
            source = obj.str("source"),
            profile = parseProfile(profileObj),
            boards = boards,
            extra = extras(obj, documentKnown),
        )
    }

    private fun parseProfile(obj: JsonObject): BoardImportProfile {
        val gridObj = obj["grid"] as? JsonObject
        val voiceObj = obj["voice"] as? JsonObject
        val barObj = obj["messageBar"] as? JsonObject
        val folderObj = obj["folderBehavior"] as? JsonObject
        val colorsObj = obj["colors"] as? JsonObject
        return BoardImportProfile(
            displayName = obj.str("displayName"),
            homeBoard = obj.str("homeBoard") ?: "",
            grid = BoardImportGrid(
                rows = gridObj?.int("rows") ?: 0,
                cols = gridObj?.int("cols") ?: 0,
            ),
            voice = BoardImportVoice(
                engine = voiceObj?.str("engine") ?: "system",
                voiceId = voiceObj?.str("voiceId") ?: "",
                rate = voiceObj?.double("rate") ?: 1.0,
                pitch = voiceObj?.double("pitch") ?: 1.0,
                buttonsUseDeviceVoice = voiceObj?.bool("buttonsUseDeviceVoice"),
            ),
            messageBar = BoardImportMessageBar(
                enabled = barObj?.bool("enabled") ?: true,
                speakOnTap = barObj?.bool("speakOnTap") ?: true,
                speakOnBarTap = barObj?.bool("speakOnBarTap") ?: true,
                clearAfterSpeak = barObj?.bool("clearAfterSpeak") ?: false,
                style = barObj?.str("style"),
                background = barObj?.str("background"),
                textAboveImage = barObj?.bool("textAboveImage"),
                deleteLast = barObj?.bool("deleteLast"),
            ),
            folderBehavior = BoardImportFolderBehavior(
                returnHomeAfterSelection = folderObj?.bool("returnHomeAfterSelection") ?: false,
                addFolderWordToBar = folderObj?.bool("addFolderWordToBar"),
            ),
            colorScheme = obj.str("colorScheme") ?: WordClass.FITZGERALD_SCHEME,
            colors = colorsObj?.mapNotNull { (k, v) -> v.jsonPrimitive.contentOrNull?.let { k to it } }?.toMap().orEmpty(),
            coreRow = obj["coreRow"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty(),
            background = obj.str("background"),
            colorMode = obj.str("colorMode"),
            extra = extras(obj, profileKnown),
        )
    }

    private fun parseBoard(obj: JsonObject): BoardImportBoard = BoardImportBoard(
        id = obj.str("id") ?: "",
        title = obj.str("title") ?: obj.str("id") ?: "",
        rows = obj.int("rows"),
        cols = obj.int("cols"),
        cells = (obj["cells"] as? JsonArray)?.mapNotNull { it as? JsonObject }?.map { parseCell(it) }.orEmpty(),
        extra = extras(obj, boardKnown),
    )

    private fun parseCell(obj: JsonObject): BoardImportCell {
        val imageObj = obj["image"] as? JsonObject
        return BoardImportCell(
            id = obj.str("id") ?: "",
            row = obj.int("row") ?: 0,
            col = obj.int("col") ?: 0,
            type = obj.str("type") ?: "word",
            label = obj.str("label") ?: obj.str("id") ?: "",
            speak = obj.str("speak"),
            pos = obj.str("pos"),
            bg = obj.str("bg"),
            border = obj.str("border"),
            image = imageObj?.let {
                BoardImportImage(source = it.str("source") ?: "", prompt = it.str("prompt"), path = it.str("path"))
            },
            target = obj.str("target"),
            action = obj.str("action"),
            addToMessage = obj.bool("addToMessage"),
            hidden = obj.bool("hidden") ?: false,
            extra = extras(obj, cellKnown),
        )
    }

    private fun encodeDocument(document: BoardImportDocument): JsonObject {
        val contents = mutableMapOf<String, JsonElement>(
            "format" to JsonPrimitive(document.format),
            "profile" to encodeProfile(document.profile),
            "boards" to JsonArray(document.boards.map { encodeBoard(it) }),
        )
        document.source?.let { contents["source"] = JsonPrimitive(it) }
        contents.putAll(document.extra)
        return JsonObject(contents)
    }

    private fun encodeProfile(profile: BoardImportProfile): JsonObject {
        val bar = profile.messageBar
        val contents = mutableMapOf<String, JsonElement>(
            "homeBoard" to JsonPrimitive(profile.homeBoard),
            "grid" to JsonObject(mapOf("rows" to JsonPrimitive(profile.grid.rows), "cols" to JsonPrimitive(profile.grid.cols))),
            "voice" to JsonObject(
                buildMap {
                    put("engine", JsonPrimitive(profile.voice.engine))
                    put("voiceId", JsonPrimitive(profile.voice.voiceId))
                    put("rate", JsonPrimitive(profile.voice.rate))
                    put("pitch", JsonPrimitive(profile.voice.pitch))
                    profile.voice.buttonsUseDeviceVoice?.let { put("buttonsUseDeviceVoice", JsonPrimitive(it)) }
                },
            ),
            "messageBar" to JsonObject(
                buildMap {
                    put("enabled", JsonPrimitive(bar.enabled))
                    put("speakOnTap", JsonPrimitive(bar.speakOnTap))
                    put("speakOnBarTap", JsonPrimitive(bar.speakOnBarTap))
                    put("clearAfterSpeak", JsonPrimitive(bar.clearAfterSpeak))
                    bar.style?.let { put("style", JsonPrimitive(it)) }
                    bar.background?.let { put("background", JsonPrimitive(it)) }
                    bar.textAboveImage?.let { put("textAboveImage", JsonPrimitive(it)) }
                    bar.deleteLast?.let { put("deleteLast", JsonPrimitive(it)) }
                },
            ),
            "folderBehavior" to JsonObject(
                buildMap {
                    put("returnHomeAfterSelection", JsonPrimitive(profile.folderBehavior.returnHomeAfterSelection))
                    profile.folderBehavior.addFolderWordToBar?.let { put("addFolderWordToBar", JsonPrimitive(it)) }
                },
            ),
            "colorScheme" to JsonPrimitive(profile.colorScheme),
            "colors" to JsonObject(profile.colors.mapValues { JsonPrimitive(it.value) }),
            "coreRow" to JsonArray(profile.coreRow.map { JsonPrimitive(it) }),
        )
        profile.displayName?.let { contents["displayName"] = JsonPrimitive(it) }
        profile.background?.let { contents["background"] = JsonPrimitive(it) }
        profile.colorMode?.let { contents["colorMode"] = JsonPrimitive(it) }
        contents.putAll(profile.extra)
        return JsonObject(contents)
    }

    private fun encodeBoard(board: BoardImportBoard): JsonObject {
        val contents = mutableMapOf<String, JsonElement>(
            "id" to JsonPrimitive(board.id),
            "title" to JsonPrimitive(board.title),
            "cells" to JsonArray(board.cells.map { encodeCell(it) }),
        )
        board.rows?.let { contents["rows"] = JsonPrimitive(it) }
        board.cols?.let { contents["cols"] = JsonPrimitive(it) }
        contents.putAll(board.extra)
        return JsonObject(contents)
    }

    private fun encodeCell(cell: BoardImportCell): JsonObject {
        val contents = mutableMapOf<String, JsonElement>(
            "id" to JsonPrimitive(cell.id),
            "row" to JsonPrimitive(cell.row),
            "col" to JsonPrimitive(cell.col),
            "type" to JsonPrimitive(cell.type),
            "label" to JsonPrimitive(cell.label),
            "hidden" to JsonPrimitive(cell.hidden),
        )
        cell.speak?.let { contents["speak"] = JsonPrimitive(it) }
        cell.pos?.let { contents["pos"] = JsonPrimitive(it) }
        cell.bg?.let { contents["bg"] = JsonPrimitive(it) }
        cell.border?.let { contents["border"] = JsonPrimitive(it) }
        cell.target?.let { contents["target"] = JsonPrimitive(it) }
        cell.action?.let { contents["action"] = JsonPrimitive(it) }
        cell.addToMessage?.let { contents["addToMessage"] = JsonPrimitive(it) }
        cell.image?.let { image ->
            contents["image"] = JsonObject(
                buildMap {
                    put("source", JsonPrimitive(image.source))
                    image.prompt?.let { put("prompt", JsonPrimitive(it)) }
                    image.path?.let { put("path", JsonPrimitive(it)) }
                },
            )
        }
        contents.putAll(cell.extra)
        return JsonObject(contents)
    }

    /** Unknown keys plus an explicit "extra" object (which wins), as iOS folds them at each level. */
    private fun extras(obj: JsonObject, known: Set<String>): Map<String, JsonElement> =
        obj.filterKeys { it !in known } + ((obj["extra"] as? JsonObject) ?: emptyMap())

    private fun JsonObject.str(key: String): String? = this[key]?.jsonPrimitive?.contentOrNull
    private fun JsonObject.int(key: String): Int? = this[key]?.jsonPrimitive?.intOrNull
    private fun JsonObject.double(key: String): Double? = this[key]?.jsonPrimitive?.doubleOrNull
    private fun JsonObject.bool(key: String): Boolean? = this[key]?.jsonPrimitive?.booleanOrNull
}
