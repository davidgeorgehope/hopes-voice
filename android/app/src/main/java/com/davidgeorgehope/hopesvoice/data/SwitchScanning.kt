package com.davidgeorgehope.hopesvoice.data

/** How the highlight moves. Off until a caregiver turns it on. */
enum class SwitchScanMode {
    OFF,
    AUTO,
    STEP,
    ;

    val title: String
        get() = when (this) {
            OFF -> "Off"
            AUTO -> "Moves by itself"
            STEP -> "I press to move"
        }

    fun encode(): String = name.lowercase()

    companion object {
        fun decode(raw: String?): SwitchScanMode = when (raw?.trim()?.lowercase()) {
            "auto" -> AUTO
            "step" -> STEP
            else -> OFF
        }
    }
}

enum class SwitchScanSpeed {
    SLOW,
    MEDIUM,
    FAST,
    ;

    val title: String
        get() = when (this) {
            SLOW -> "Slow"
            MEDIUM -> "Medium"
            FAST -> "Fast"
        }

    val seconds: Double
        get() = when (this) {
            SLOW -> 2.5
            MEDIUM -> 1.5
            FAST -> 0.8
        }

    val firstPauseSeconds: Double get() = seconds * 1.5

    fun encode(): String = name.lowercase()

    companion object {
        fun decode(raw: String?): SwitchScanSpeed = when (raw?.trim()?.lowercase()) {
            "slow" -> SLOW
            "fast" -> FAST
            else -> MEDIUM
        }
    }
}

/** Item scan matches iOS. Row scan highlights a row or group first, then the items in it. */
enum class SwitchScanPattern {
    ITEM,
    ROW,
    ;

    val title: String
        get() = when (this) {
            ITEM -> "One at a time"
            ROW -> "Rows, then items"
        }

    fun encode(): String = name.lowercase()

    companion object {
        fun decode(raw: String?): SwitchScanPattern = when (raw?.trim()?.lowercase()) {
            "row", "rows", "group" -> ROW
            else -> ITEM
        }
    }
}

data class SwitchScanSettings(
    val mode: SwitchScanMode = SwitchScanMode.OFF,
    val speed: SwitchScanSpeed = SwitchScanSpeed.MEDIUM,
    val pauseOnFirst: Boolean = true,
    val speakName: Boolean = false,
    val selectKey: String = "space",
    val nextKey: String = "return",
    val pattern: SwitchScanPattern = SwitchScanPattern.ITEM,
) {
    companion object {
        val DEFAULT = SwitchScanSettings()

        fun encode(value: SwitchScanSettings): Map<String, String> = mapOf(
            "mode" to value.mode.encode(),
            "speed" to value.speed.encode(),
            "pauseOnFirst" to value.pauseOnFirst.toString(),
            "speakName" to value.speakName.toString(),
            "selectKey" to value.selectKey,
            "nextKey" to value.nextKey,
            "pattern" to value.pattern.encode(),
        )

        fun decode(
            mode: String? = null,
            speed: String? = null,
            pauseOnFirst: Boolean? = null,
            speakName: Boolean? = null,
            selectKey: String? = null,
            nextKey: String? = null,
            pattern: String? = null,
        ): SwitchScanSettings = SwitchScanSettings(
            mode = SwitchScanMode.decode(mode),
            speed = SwitchScanSpeed.decode(speed),
            pauseOnFirst = pauseOnFirst ?: true,
            speakName = speakName ?: false,
            selectKey = selectKey?.ifBlank { "space" } ?: "space",
            nextKey = nextKey?.ifBlank { "return" } ?: "return",
            pattern = SwitchScanPattern.decode(pattern),
        )
    }
}

enum class SwitchScanGroup {
    BAR,
    FOLDERS,
    CORE,
    RECENTS,
    BOARD,
    ;

    val title: String
        get() = when (this) {
            BAR -> "Message bar"
            FOLDERS -> "Folders"
            CORE -> "Core words"
            RECENTS -> "Recents"
            BOARD -> "Board"
        }
}

data class SwitchScanTarget(
    val id: String,
    val name: String,
    val group: SwitchScanGroup,
    val row: Int = 0,
)

fun interface ScanScheduler {
    /** Schedule [action] after [seconds]. Return a cancel function. */
    fun schedule(seconds: Double, action: () -> Unit): () -> Unit
}

/** In-app scanning for one or two switches (or keyboard keys). */
class SwitchScanner(
    private val scheduler: ScanScheduler = ScanScheduler { _, _ -> {} },
) {
    var settings: SwitchScanSettings = SwitchScanSettings.DEFAULT
        private set
    var targets: List<SwitchScanTarget> = emptyList()
        private set
    var currentID: String? = null
        private set
    var showingSetup: Boolean = false
    var onActivate: ((SwitchScanTarget) -> Unit)? = null
    var onCue: ((String) -> Unit)? = null

    private var index = 0
    private var isFirst = true
    private var cancelTimer: (() -> Unit)? = null
    private var rowPhase: Boolean = false
    private var rows: List<ScanRow> = emptyList()
    private var rowIndex = 0
    private var itemsInRow: List<SwitchScanTarget> = emptyList()

    val isOn: Boolean get() = settings.mode != SwitchScanMode.OFF

    val current: SwitchScanTarget?
        get() {
            val id = currentID ?: return null
            itemsInRow.firstOrNull { it.id == id }?.let { return it }
            return targets.firstOrNull { it.id == id }
        }

    val highlightID: String? get() = currentID

    fun apply(settings: SwitchScanSettings) {
        this.settings = settings
        if (isOn) {
            if (currentID == null) moveToStart()
            restartTimer()
        } else {
            stop()
        }
    }

    fun setTargets(new: List<SwitchScanTarget>) {
        val previous = currentID
        targets = new
        rebuildRows()
        if (settings.pattern == SwitchScanPattern.ROW && rowPhase) {
            if (previous != null) {
                val row = rows.indexOfFirst { it.id == previous || it.items.any { item -> item.id == previous } }
                if (row >= 0) {
                    rowIndex = row
                    currentID = rows[row].id
                    restartTimer()
                    return
                }
            }
            if (isOn) moveToStart() else {
                currentID = null
                index = 0
            }
            return
        }
        if (previous != null) {
            val i = new.indexOfFirst { it.id == previous }
            if (i >= 0) {
                index = i
                currentID = previous
                itemsInRow = new
                if (isOn) restartTimer()
                return
            }
        }
        if (isOn) moveToStart() else {
            currentID = null
            index = 0
        }
        if (isOn) restartTimer()
    }

    fun moveToStart() {
        isFirst = true
        if (settings.pattern == SwitchScanPattern.ROW && rows.isNotEmpty()) {
            rowPhase = true
            rowIndex = 0
            index = 0
            itemsInRow = emptyList()
            currentID = rows.first().id
            cue(rows.first().name)
            restartTimer()
            return
        }
        rowPhase = false
        itemsInRow = targets
        index = 0
        currentID = targets.firstOrNull()?.id
        cueIfNeeded()
        restartTimer()
    }

    fun moveNext() {
        if (settings.pattern == SwitchScanPattern.ROW && rowPhase) {
            if (rows.isEmpty()) return
            rowIndex = (rowIndex + 1) % rows.size
            isFirst = false
            currentID = rows[rowIndex].id
            cue(rows[rowIndex].name)
            restartTimer()
            return
        }
        val list = if (itemsInRow.isNotEmpty()) itemsInRow else targets
        if (list.isEmpty()) return
        index = (index + 1) % list.size
        isFirst = false
        currentID = list[index].id
        cueIfNeeded()
        restartTimer()
    }

    fun select() {
        if (settings.pattern == SwitchScanPattern.ROW && rowPhase) {
            val row = rows.getOrNull(rowIndex) ?: return
            rowPhase = false
            itemsInRow = row.items
            index = 0
            isFirst = true
            currentID = row.items.firstOrNull()?.id
            cueIfNeeded()
            restartTimer()
            return
        }
        val target = current ?: return
        onActivate?.invoke(target)
    }

    /** True when the key was used as a switch, so it should not type into a field. */
    fun handleKey(key: String): Boolean {
        if (!isOn) return false
        val name = normalizedKey(key)
        if (name == normalizedKey(settings.selectKey)) {
            select()
            return true
        }
        if (settings.mode == SwitchScanMode.STEP && name == normalizedKey(settings.nextKey)) {
            moveNext()
            return true
        }
        return false
    }

    fun stop() {
        cancelTimer?.invoke()
        cancelTimer = null
        currentID = null
        isFirst = true
        index = 0
        rowPhase = false
        rowIndex = 0
        itemsInRow = emptyList()
    }

    fun restartTimer() {
        cancelTimer?.invoke()
        cancelTimer = null
        if (settings.mode != SwitchScanMode.AUTO || !isOn || currentID == null) return
        val empty = if (settings.pattern == SwitchScanPattern.ROW && rowPhase) rows.isEmpty()
        else (if (itemsInRow.isNotEmpty()) itemsInRow else targets).isEmpty()
        if (empty) return
        val wait = if (isFirst && settings.pauseOnFirst) settings.speed.firstPauseSeconds else settings.speed.seconds
        cancelTimer = scheduler.schedule(wait) { moveNext() }
    }

    private fun cueIfNeeded() {
        val name = current?.name ?: return
        cue(name)
    }

    private fun cue(name: String) {
        if (!settings.speakName || name.isEmpty()) return
        onCue?.invoke(name)
    }

    private data class ScanRow(val id: String, val name: String, val items: List<SwitchScanTarget>)

    private fun rebuildRows() {
        val grouped = linkedMapOf<String, MutableList<SwitchScanTarget>>()
        for (target in targets) {
            val key = when (target.group) {
                SwitchScanGroup.BOARD -> "board-${target.row}"
                else -> target.group.name.lowercase()
            }
            grouped.getOrPut(key) { mutableListOf() }.add(target)
        }
        rows = grouped.map { (key, items) ->
            val first = items.first()
            val name = if (first.group == SwitchScanGroup.BOARD) {
                "Row ${first.row + 1}"
            } else {
                first.group.title
            }
            ScanRow(id = "row-$key", name = name, items = items)
        }
    }

    companion object {
        fun normalizedKey(raw: String): String {
            val lowered = raw.lowercase()
            if (lowered.contains("\t")) return "tab"
            if (lowered.contains("\r") || lowered.contains("\n")) return "return"
            val trimmed = lowered.trim()
            return when (trimmed) {
                "", " ", "space", "spacebar" -> "space"
                "enter", "return" -> "return"
                "tab" -> "tab"
                else -> trimmed
            }
        }

        fun keyNameFromKeyCode(keyCode: Int, unicodeChar: Int = 0): String? = when (keyCode) {
            62 -> "space" // KEYCODE_SPACE
            66 -> "return" // KEYCODE_ENTER
            61 -> "tab" // KEYCODE_TAB
            22 -> "right" // KEYCODE_DPAD_RIGHT
            21 -> "left"
            20 -> "down"
            19 -> "up"
            else -> if (unicodeChar > 0) unicodeChar.toChar().toString() else null
        }
    }
}
