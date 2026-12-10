package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

/** One level of the open folder path, saved so a relaunch reopens it (#161). */
data class SavedFolder(val id: String, val name: String)

/** Per-profile settings that the caregiver can change. */
data class ProfilePreferences(
    val messageBar: MessageBarSettings = MessageBarSettings.DEFAULT,
    val touch: TouchSettings = TouchSettings.DEFAULT,
    val keepMessageHistory: Boolean = true,
    val colors: ColorSettings = ColorSettings.DEFAULT,
    val display: ButtonDisplay = ButtonDisplay.DEFAULT,
    val childCanSearch: Boolean = false,
    val recentSearches: List<String> = emptyList(),
    val wordFormKinds: WordForms.Kinds = WordForms.Kinds.ALL,
    val verbFormLevel: WordForms.VerbLevel = WordForms.VerbLevel.MORE,
    val typingSpeak: TypingSpeakSettings = TypingSpeakSettings.DEFAULT,
    val paging: BoardPaging = BoardPaging.DEFAULT,
    val gridColumns: Int = 0,
    val gridRows: Int = 0,
    val showMessageVolume: Boolean = false,
    val showRecents: Boolean = true,
    val switchScan: SwitchScanSettings = SwitchScanSettings.DEFAULT,
    val syncsMessageHistory: Boolean = false,
    /** Folders open when the app last showed a board, outermost first; empty means Home. */
    val openFolderPath: List<SavedFolder> = emptyList(),
    /** Device voice, rate and pitch (#165). */
    val voice: VoiceSettings = VoiceSettings.DEFAULT,
    /** Folders on the default board with their own columns and rows, by folder id (#163). */
    val folderGridSizes: Map<String, FolderGridSize> = emptyMap(),
    /** Board background and message bar style (#169). */
    val look: BoardLook = BoardLook(),
    /** Starting-board preset (#172). Null: never chosen, the whole Home shows. */
    val starterBoard: StarterBoard? = null,
    /** Words not ready yet: empty spots or dimmed "coming soon" (#172). Null means coming soon. */
    val notReadyStyle: NotReadyStyle? = null,
    /** How many leading Home seats are shown. Null follows [starterBoard]. */
    val starterShownCount: Int? = null,
) {
    val resolvedStarterBoard: StarterBoard get() = starterBoard ?: StarterBoard.CORE_AND_FOLDERS
    val resolvedNotReadyStyle: NotReadyStyle get() = notReadyStyle ?: NotReadyStyle.COMING_SOON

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
                    "buttonStyles" to JsonObject(
                        value.colors.styles.mapValues { (_, style) ->
                            JsonObject(mapOf("backgroundHex" to JsonPrimitive(style.backgroundHex), "borderHex" to JsonPrimitive(style.borderHex)))
                        },
                    ),
                    "contentMode" to JsonPrimitive(value.display.content.encode()),
                    "wordAbovePicture" to JsonPrimitive(value.display.wordAbovePicture),
                    "textSize" to JsonPrimitive(value.display.textSize.encode()),
                    "childCanSearch" to JsonPrimitive(value.childCanSearch),
                    "recentSearches" to recents,
                    "showNounForms" to JsonPrimitive(value.wordFormKinds.nouns),
                    "showVerbForms" to JsonPrimitive(value.wordFormKinds.verbs),
                    "showPronounForms" to JsonPrimitive(value.wordFormKinds.pronouns),
                    "showAdjectiveForms" to JsonPrimitive(value.wordFormKinds.adjectives),
                    "verbFormLevel" to JsonPrimitive(value.verbFormLevel.encode()),
                    "speakTypedLetters" to JsonPrimitive(value.typingSpeak.letters),
                    "speakTypedWords" to JsonPrimitive(value.typingSpeak.words),
                    "speakTypedSentences" to JsonPrimitive(value.typingSpeak.sentences),
                    "speakTypedPunctuation" to JsonPrimitive(value.typingSpeak.punctuation),
                    "bigKeyboardKeys" to JsonPrimitive(value.typingSpeak.bigKeys),
                    "showPageButtons" to JsonPrimitive(value.paging.showButtons),
                    "scrollByPage" to JsonPrimitive(value.paging.scrollByPage),
                    "gridColumns" to JsonPrimitive(value.gridColumns),
                    "gridRows" to JsonPrimitive(value.gridRows),
                    "showMessageVolume" to JsonPrimitive(value.showMessageVolume),
                    "showRecents" to JsonPrimitive(value.showRecents),
                    "switchScanMode" to JsonPrimitive(value.switchScan.mode.encode()),
                    "switchScanSpeed" to JsonPrimitive(value.switchScan.speed.encode()),
                    "switchScanPauseOnFirst" to JsonPrimitive(value.switchScan.pauseOnFirst),
                    "switchScanSpeakName" to JsonPrimitive(value.switchScan.speakName),
                    "switchScanSelectKey" to JsonPrimitive(value.switchScan.selectKey),
                    "switchScanNextKey" to JsonPrimitive(value.switchScan.nextKey),
                    "switchScanPattern" to JsonPrimitive(value.switchScan.pattern.encode()),
                    "syncsMessageHistory" to JsonPrimitive(value.syncsMessageHistory),
                    "folderGridSizes" to JsonObject(
                        value.folderGridSizes.mapValues { (_, s) -> JsonObject(mapOf("columns" to JsonPrimitive(s.columns), "rows" to JsonPrimitive(s.rows))) },
                    ),
                    "backgroundHex" to JsonPrimitive(value.look.backgroundHex),
                    "messageBarStyle" to JsonPrimitive(value.look.barStyle.encode()),
                    "voiceId" to JsonPrimitive(value.voice.voiceId),
                    "voiceRate" to JsonPrimitive(value.voice.rate),
                    "voicePitch" to JsonPrimitive(value.voice.pitch),
                    "buttonsUseDeviceVoice" to JsonPrimitive(value.voice.buttonsUseDeviceVoice),
                    "starterBoard" to (value.starterBoard?.let { JsonPrimitive(it.raw) } ?: kotlinx.serialization.json.JsonNull),
                    "notReadyStyle" to (value.notReadyStyle?.let { JsonPrimitive(it.raw) } ?: kotlinx.serialization.json.JsonNull),
                    "starterShownCount" to (value.starterShownCount?.let { JsonPrimitive(it) } ?: kotlinx.serialization.json.JsonNull),
                    "openFolderPath" to JsonArray(
                        value.openFolderPath.map { JsonObject(mapOf("id" to JsonPrimitive(it.id), "name" to JsonPrimitive(it.name))) },
                    ),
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
                    styles = (obj["buttonStyles"] as? JsonObject)?.mapNotNull { (id, raw) ->
                        val o = raw as? JsonObject ?: return@mapNotNull null
                        val bg = o["backgroundHex"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                        id to CellStyle(bg, o["borderHex"]?.jsonPrimitive?.contentOrNull ?: CellStyle.DEFAULT.borderHex)
                    }?.toMap().orEmpty(),
                ),
                display = ButtonDisplay(
                    content = ButtonContentMode.decode(obj["contentMode"]?.jsonPrimitive?.contentOrNull),
                    wordAbovePicture = obj["wordAbovePicture"]?.jsonPrimitive?.booleanOrNull ?: false,
                    textSize = ButtonTextSize.decode(obj["textSize"]?.jsonPrimitive?.contentOrNull),
                ),
                childCanSearch = obj["childCanSearch"]?.jsonPrimitive?.booleanOrNull ?: false,
                recentSearches = recents,
                wordFormKinds = WordForms.Kinds(
                    nouns = obj["showNounForms"]?.jsonPrimitive?.booleanOrNull ?: true,
                    verbs = obj["showVerbForms"]?.jsonPrimitive?.booleanOrNull ?: true,
                    pronouns = obj["showPronounForms"]?.jsonPrimitive?.booleanOrNull ?: true,
                    adjectives = obj["showAdjectiveForms"]?.jsonPrimitive?.booleanOrNull ?: true,
                ),
                verbFormLevel = WordForms.VerbLevel.decode(obj["verbFormLevel"]?.jsonPrimitive?.contentOrNull),
                typingSpeak = TypingSpeakSettings(
                    letters = obj["speakTypedLetters"]?.jsonPrimitive?.booleanOrNull ?: false,
                    words = obj["speakTypedWords"]?.jsonPrimitive?.booleanOrNull ?: false,
                    sentences = obj["speakTypedSentences"]?.jsonPrimitive?.booleanOrNull ?: true,
                    punctuation = obj["speakTypedPunctuation"]?.jsonPrimitive?.booleanOrNull ?: false,
                    bigKeys = obj["bigKeyboardKeys"]?.jsonPrimitive?.booleanOrNull ?: true,
                ),
                paging = BoardPaging(
                    showButtons = obj["showPageButtons"]?.jsonPrimitive?.booleanOrNull ?: false,
                    scrollByPage = obj["scrollByPage"]?.jsonPrimitive?.booleanOrNull ?: true,
                ),
                gridColumns = obj["gridColumns"]?.jsonPrimitive?.intOrNull ?: 0,
                gridRows = obj["gridRows"]?.jsonPrimitive?.intOrNull ?: 0,
                showMessageVolume = obj["showMessageVolume"]?.jsonPrimitive?.booleanOrNull ?: false,
                showRecents = obj["showRecents"]?.jsonPrimitive?.booleanOrNull ?: true,
                switchScan = SwitchScanSettings.decode(
                    mode = obj["switchScanMode"]?.jsonPrimitive?.contentOrNull,
                    speed = obj["switchScanSpeed"]?.jsonPrimitive?.contentOrNull,
                    pauseOnFirst = obj["switchScanPauseOnFirst"]?.jsonPrimitive?.booleanOrNull,
                    speakName = obj["switchScanSpeakName"]?.jsonPrimitive?.booleanOrNull,
                    selectKey = obj["switchScanSelectKey"]?.jsonPrimitive?.contentOrNull,
                    nextKey = obj["switchScanNextKey"]?.jsonPrimitive?.contentOrNull,
                    pattern = obj["switchScanPattern"]?.jsonPrimitive?.contentOrNull,
                ),
                syncsMessageHistory = obj["syncsMessageHistory"]?.jsonPrimitive?.booleanOrNull ?: false,
                folderGridSizes = (obj["folderGridSizes"] as? JsonObject)?.mapNotNull { (id, v) ->
                    val o = v as? JsonObject ?: return@mapNotNull null
                    val c = o["columns"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
                    val r = o["rows"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
                    id to FolderGridSize(c.coerceIn(GridSize.COLUMN_RANGE), r.coerceIn(GridSize.ROW_RANGE))
                }?.toMap().orEmpty(),
                look = BoardLook(
                    backgroundHex = obj["backgroundHex"]?.jsonPrimitive?.contentOrNull?.let { BoardLook.normalized(it) } ?: BoardLook.DEFAULT_BACKGROUND,
                    barStyle = MessageBarStyle.decode(obj["messageBarStyle"]?.jsonPrimitive?.contentOrNull),
                ),
                voice = VoiceSettings(
                    voiceId = obj["voiceId"]?.jsonPrimitive?.contentOrNull ?: "",
                    rate = obj["voiceRate"]?.jsonPrimitive?.doubleOrNull ?: 1.0,
                    pitch = obj["voicePitch"]?.jsonPrimitive?.doubleOrNull ?: 1.0,
                    buttonsUseDeviceVoice = obj["buttonsUseDeviceVoice"]?.jsonPrimitive?.booleanOrNull ?: false,
                ).clamped(),
                starterBoard = StarterBoard.decode((obj["starterBoard"] as? JsonPrimitive)?.contentOrNull),
                notReadyStyle = NotReadyStyle.decode((obj["notReadyStyle"] as? JsonPrimitive)?.contentOrNull),
                starterShownCount = (obj["starterShownCount"] as? JsonPrimitive)?.intOrNull,
                openFolderPath = (obj["openFolderPath"] as? JsonArray)?.mapNotNull { level ->
                    val o = level as? JsonObject ?: return@mapNotNull null
                    val id = o["id"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                    SavedFolder(id, o["name"]?.jsonPrimitive?.contentOrNull ?: id)
                }.orEmpty(),
            )
        }
    }
}
