package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

/** Per-profile settings that the caregiver can change. */
data class ProfilePreferences(
    val messageBar: MessageBarSettings = MessageBarSettings.DEFAULT,
    val touch: TouchSettings = TouchSettings.DEFAULT,
    val keepMessageHistory: Boolean = true,
    val colors: ColorSettings = ColorSettings.DEFAULT,
    val display: ButtonDisplay = ButtonDisplay.DEFAULT,
    val childCanSearch: Boolean = false,
    val recentSearches: List<String> = emptyList(),
) {
    companion object {
        val DEFAULT = ProfilePreferences()
    }
}

interface ProfilePreferencesStore {
    fun read(): ProfilePreferences
    fun write(value: ProfilePreferences)
}

class MemoryProfilePreferencesStore(
    initial: ProfilePreferences = ProfilePreferences.DEFAULT,
) : ProfilePreferencesStore {
    private var value: ProfilePreferences = initial
    override fun read(): ProfilePreferences = value
    override fun write(value: ProfilePreferences) { this.value = value }
}

class FileProfilePreferencesStore(private val file: File) : ProfilePreferencesStore {
    override fun read(): ProfilePreferences {
        if (!file.isFile) return ProfilePreferences.DEFAULT
        return decode(file.readText())
    }

    override fun write(value: ProfilePreferences) {
        file.parentFile?.mkdirs()
        file.writeText(encode(value))
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun encode(value: ProfilePreferences): String {
            val colors = JsonObject(value.colors.colors.mapValues { JsonPrimitive(it.value) })
            val recents = JsonArray(value.recentSearches.map { JsonPrimitive(it) })
            val obj = JsonObject(
                mapOf(
                    "speakOnTap" to JsonPrimitive(value.messageBar.speakOnTap),
                    "speakOnBarTap" to JsonPrimitive(value.messageBar.speakOnBarTap),
                    "clearAfterSpeak" to JsonPrimitive(value.messageBar.clearAfterSpeak),
                    "holdToSelectSeconds" to (value.touch.holdToSelectSeconds?.let { JsonPrimitive(it) } ?: JsonPrimitive(0.0)),
                    "ignoreRepeatSeconds" to (value.touch.ignoreRepeatSeconds?.let { JsonPrimitive(it) } ?: JsonPrimitive(0.0)),
                    "afterWord" to JsonPrimitive(value.touch.afterWord.encode()),
                    "keepMessageHistory" to JsonPrimitive(value.keepMessageHistory),
                    "colorScheme" to JsonPrimitive(value.colors.scheme),
                    "colorMode" to JsonPrimitive(value.colors.mode.encode()),
                    "colors" to colors,
                    "contentMode" to JsonPrimitive(value.display.content.encode()),
                    "wordAbovePicture" to JsonPrimitive(value.display.wordAbovePicture),
                    "textSize" to JsonPrimitive(value.display.textSize.encode()),
                    "childCanSearch" to JsonPrimitive(value.childCanSearch),
                    "recentSearches" to recents,
                ),
            )
            return obj.toString()
        }

        fun decode(text: String): ProfilePreferences {
            val obj = try {
                json.parseToJsonElement(text).jsonObject
            } catch (_: Exception) {
                return ProfilePreferences.DEFAULT
            }
            val messageBar = MessageBarSettings(
                speakOnTap = obj["speakOnTap"]?.jsonPrimitive?.booleanOrNull ?: true,
                speakOnBarTap = obj["speakOnBarTap"]?.jsonPrimitive?.booleanOrNull ?: true,
                clearAfterSpeak = obj["clearAfterSpeak"]?.jsonPrimitive?.booleanOrNull ?: false,
            )
            val hold = obj["holdToSelectSeconds"]?.jsonPrimitive?.doubleOrNull
            val repeat = obj["ignoreRepeatSeconds"]?.jsonPrimitive?.doubleOrNull
            val after = AfterWord.decode(obj["afterWord"]?.jsonPrimitive?.contentOrNull) ?: AfterWord.STAY
            val keep = obj["keepMessageHistory"]?.jsonPrimitive?.booleanOrNull ?: true
            val colorMap = (obj["colors"] as? JsonObject)?.mapNotNull { (k, v) ->
                v.jsonPrimitive.contentOrNull?.let { k to it }
            }?.toMap().orEmpty()
            val recents = (obj["recentSearches"] as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
            return ProfilePreferences(
                messageBar = messageBar,
                touch = TouchSettings(
                    holdToSelectSeconds = hold.takeUnless { it == null || it == 0.0 },
                    ignoreRepeatSeconds = repeat.takeUnless { it == null || it == 0.0 },
                    afterWord = after,
                ),
                keepMessageHistory = keep,
                colors = ColorSettings(
                    scheme = obj["colorScheme"]?.jsonPrimitive?.contentOrNull ?: ColorSettings.DEFAULT.scheme,
                    mode = obj["colorMode"]?.jsonPrimitive?.contentOrNull?.let { ColorMode.decode(it) } ?: ColorSettings.DEFAULT.mode,
                    colors = colorMap,
                ),
                display = ButtonDisplay(
                    content = ButtonContentMode.decode(obj["contentMode"]?.jsonPrimitive?.contentOrNull),
                    wordAbovePicture = obj["wordAbovePicture"]?.jsonPrimitive?.booleanOrNull ?: false,
                    textSize = ButtonTextSize.decode(obj["textSize"]?.jsonPrimitive?.contentOrNull),
                ),
                childCanSearch = obj["childCanSearch"]?.jsonPrimitive?.booleanOrNull ?: false,
                recentSearches = recents,
            )
        }
    }
}
