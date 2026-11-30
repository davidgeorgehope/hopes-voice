package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

/** First-run checklist, one-time hints, and short Help for caregivers. Never used in kid mode. */
class CaregiverHelp(
    private val store: CaregiverHelpStore = MemoryCaregiverHelpStore(),
) {
    var checklistDismissed: Boolean = false
        private set
    var completedItems: Set<ChecklistItem> = emptySet()
        private set
    var suppressedHints: Set<HelpHint> = emptySet()
        private set
    var activeHint: HelpHint? = null
        private set
    var showingHelp: Boolean = false
    var showingChecklist: Boolean = false
    private var offeredThisSession: Boolean = false

    init {
        val saved = store.read()
        checklistDismissed = saved.checklistDismissed
        completedItems = saved.completed
        suppressedHints = saved.suppressedHints
    }

    val allItemsComplete: Boolean
        get() = ChecklistItem.entries.toSet().all { it in completedItems }

    fun isComplete(item: ChecklistItem): Boolean = item in completedItems

    fun toggle(item: ChecklistItem) {
        completedItems = if (item in completedItems) completedItems - item else completedItems + item
        persist()
    }

    fun mark(item: ChecklistItem) {
        if (item in completedItems) return
        completedItems = completedItems + item
        persist()
    }

    /** Close the list for this session only. It can appear the next time caregiver tools open. */
    fun skipForNow() {
        showingChecklist = false
    }

    /** Never auto-show the checklist again. Help stays in Settings. */
    fun dismissForGood() {
        checklistDismissed = true
        showingChecklist = false
        persist()
    }

    fun offerChecklistIfNeeded(isCaregiver: Boolean, isKidMode: Boolean, force: Boolean = false) {
        if (!isCaregiver || isKidMode || checklistDismissed) {
            if (!isCaregiver || isKidMode) showingChecklist = false
            return
        }
        if (offeredThisSession) return
        offeredThisSession = true
        showingChecklist = true
    }

    fun presentHelp() {
        showingHelp = true
        showingChecklist = false
    }

    fun closeHelp() {
        showingHelp = false
    }

    fun suppressHint(hint: HelpHint) {
        suppressedHints = suppressedHints + hint
        if (activeHint == hint) activeHint = null
        persist()
    }

    fun dismissHint() {
        activeHint?.let { suppressedHints = suppressedHints + it }
        activeHint = null
        persist()
    }

    /** Show the first hint that has not been dismissed, caregiver mode only. */
    fun offerNextHint(isCaregiver: Boolean, isKidMode: Boolean, force: Boolean = false) {
        if (!isCaregiver || isKidMode) {
            activeHint = null
            return
        }
        if (activeHint != null && !force) return
        activeHint = HelpHint.entries.firstOrNull { it !in suppressedHints }
    }

    fun resetForTests() {
        checklistDismissed = false
        completedItems = emptySet()
        suppressedHints = emptySet()
        activeHint = null
        showingHelp = false
        showingChecklist = false
        offeredThisSession = false
        persist()
    }

    private fun persist() {
        store.write(
            CaregiverHelpState(
                checklistDismissed = checklistDismissed,
                completed = completedItems,
                suppressedHints = suppressedHints,
            ),
        )
    }

    companion object {
        const val GETTING_STARTED_URL =
            "https://github.com/davidgeorgehope/hopes-voice/blob/main/docs/getting-started.md"
        const val SUPPORT_URL = "https://hopesvoice.davidgeorgehope.com"
    }
}

data class CaregiverHelpState(
    val checklistDismissed: Boolean = false,
    val completed: Set<ChecklistItem> = emptySet(),
    val suppressedHints: Set<HelpHint> = emptySet(),
)

interface CaregiverHelpStore {
    fun read(): CaregiverHelpState
    fun write(value: CaregiverHelpState)
}

class MemoryCaregiverHelpStore(initial: CaregiverHelpState = CaregiverHelpState()) : CaregiverHelpStore {
    private var value = initial
    override fun read(): CaregiverHelpState = value
    override fun write(value: CaregiverHelpState) {
        this.value = value
    }
}

class FileCaregiverHelpStore(private val file: File) : CaregiverHelpStore {
    override fun read(): CaregiverHelpState {
        if (!file.isFile) return CaregiverHelpState()
        return decode(file.readText())
    }

    override fun write(value: CaregiverHelpState) {
        file.parentFile?.mkdirs()
        file.writeText(encode(value))
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun encode(value: CaregiverHelpState): String = JsonObject(
            mapOf(
                "checklistDismissed" to JsonPrimitive(value.checklistDismissed),
                "completed" to JsonArray(value.completed.map { JsonPrimitive(it.encode()) }.sortedBy { it.content }),
                "suppressedHints" to JsonArray(value.suppressedHints.map { JsonPrimitive(it.encode()) }.sortedBy { it.content }),
            ),
        ).toString()

        fun decode(text: String): CaregiverHelpState = try {
            val obj = json.parseToJsonElement(text).jsonObject
            CaregiverHelpState(
                checklistDismissed = obj["checklistDismissed"]?.jsonPrimitive?.booleanOrNull ?: false,
                completed = (obj["completed"] as? JsonArray)
                    ?.mapNotNull { ChecklistItem.decode(it.jsonPrimitive.contentOrNull) }
                    ?.toSet()
                    .orEmpty(),
                suppressedHints = (obj["suppressedHints"] as? JsonArray)
                    ?.mapNotNull { HelpHint.decode(it.jsonPrimitive.contentOrNull) }
                    ?.toSet()
                    .orEmpty(),
            )
        } catch (_: Exception) {
            CaregiverHelpState()
        }
    }
}

enum class ChecklistItem {
    ADD_PICTURE,
    ADD_WORD,
    SAVE_PHRASE,
    TRY_WORD_FORMS,
    TURN_ON_SYNC,
    ;

    val title: String
        get() = when (this) {
            ADD_PICTURE -> "Add a picture"
            ADD_WORD -> "Add a word"
            SAVE_PHRASE -> "Save a phrase"
            TRY_WORD_FORMS -> "Try word forms"
            TURN_ON_SYNC -> "Turn on sync"
        }

    val detail: String
        get() = when (this) {
            ADD_PICTURE -> "Open a word and choose or take a picture."
            ADD_WORD -> "Use Add word and type the word."
            SAVE_PHRASE -> "Build a sentence, then save it in History."
            TRY_WORD_FORMS -> "Hold a word to hear other forms, then pick one."
            TURN_ON_SYNC -> "Optional. Settings can pair a second device."
        }

    fun encode(): String = when (this) {
        ADD_PICTURE -> "addPicture"
        ADD_WORD -> "addWord"
        SAVE_PHRASE -> "savePhrase"
        TRY_WORD_FORMS -> "tryWordForms"
        TURN_ON_SYNC -> "turnOnSync"
    }

    companion object {
        fun decode(raw: String?): ChecklistItem? = when (raw?.trim()) {
            "addPicture" -> ADD_PICTURE
            "addWord" -> ADD_WORD
            "savePhrase" -> SAVE_PHRASE
            "tryWordForms" -> TRY_WORD_FORMS
            "turnOnSync" -> TURN_ON_SYNC
            else -> null
        }
    }
}

enum class HelpHint {
    WORD_FORMS,
    HIDE_WORD,
    SHARE_FOLDER,
    ;

    val text: String
        get() = when (this) {
            WORD_FORMS -> "Hold a word to see other forms, like want / wanted / will want."
            HIDE_WORD -> "You can hide a word from the board without deleting it."
            SHARE_FOLDER -> "In Edit, open a folder to share it as a file."
        }

    fun encode(): String = when (this) {
        WORD_FORMS -> "wordForms"
        HIDE_WORD -> "hideWord"
        SHARE_FOLDER -> "shareFolder"
    }

    companion object {
        fun decode(raw: String?): HelpHint? = when (raw?.trim()) {
            "wordForms" -> WORD_FORMS
            "hideWord" -> HIDE_WORD
            "shareFolder" -> SHARE_FOLDER
            else -> null
        }
    }
}

data class HelpTopic(
    val id: String,
    val title: String,
    val steps: List<String>,
    val caption: String,
)

object HelpTopics {
    val ALL: List<HelpTopic> = listOf(
        HelpTopic(
            id = "unlock",
            title = "Unlock caregiver tools",
            steps = listOf(
                "Open the app. The child's board is ready to use right away.",
                "Hold the title at the top of the screen until caregiver tools appear.",
                "Tap Lock or Done editing to go back to a simple board.",
            ),
            caption = "Kid mode never shows Help or the first-run list.",
        ),
        HelpTopic(
            id = "hide",
            title = "Hide a word",
            steps = listOf(
                "Unlock caregiver tools and tap Edit.",
                "Hold the word you want to hide, or open the editor.",
                "Choose Hide. You can bring it back later from Hidden.",
            ),
            caption = "Hide leaves the word off this board. It does not delete it.",
        ),
        HelpTopic(
            id = "picture",
            title = "Change a picture",
            steps = listOf(
                "Unlock caregiver tools and tap the word.",
                "Open the editor and choose a new picture.",
                "Save. The child will see the new picture.",
            ),
            caption = "You can use a picture made by the app or one you pick.",
        ),
        HelpTopic(
            id = "photo",
            title = "Take a photo",
            steps = listOf(
                "Unlock caregiver tools and open the word's editor.",
                "Take a photo or choose one from the library.",
                "Save. That photo stays on this device as a family photo.",
            ),
            caption = "Family photos are not sent on with a shared folder unless you choose to include them.",
        ),
        HelpTopic(
            id = "backup",
            title = "Back up this board",
            steps = listOf(
                "Unlock caregiver tools and open Settings.",
                "Choose Export board.",
                "Keep the file somewhere safe so you can restore it later.",
            ),
            caption = "A backup is one file with the boards, edits, and on-device photos.",
        ),
        HelpTopic(
            id = "sync",
            title = "Set up a second device",
            steps = listOf(
                "On the first device, open Settings and turn on sync, then follow the pairing steps.",
                "On the second device, open Settings and join with the code or link from the first device.",
                "After they pair, edits can travel between the two. A backup file also works if you would rather not use sync.",
            ),
            caption = "Sync is optional.",
        ),
    )
}
