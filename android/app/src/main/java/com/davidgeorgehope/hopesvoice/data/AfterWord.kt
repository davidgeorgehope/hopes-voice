package com.davidgeorgehope.hopesvoice.data

/**
 * Where to go after a word is chosen. A button can override the profile default
 * (`after`) and, separately, what a hold does (`onHold`).
 */
enum class AfterWordKind {
    STAY,
    HOME,
    BACK,
    FOLDER,
}

data class AfterWord(
    val kind: AfterWordKind,
    val folderId: String? = null,
) {
    val isStay: Boolean get() = kind == AfterWordKind.STAY

    fun encode(): String = when (kind) {
        AfterWordKind.STAY -> "stay"
        AfterWordKind.HOME -> "home"
        AfterWordKind.BACK -> "back"
        AfterWordKind.FOLDER -> "folder:" + (folderId ?: "")
    }

    companion object {
        val STAY = AfterWord(AfterWordKind.STAY)
        val HOME = AfterWord(AfterWordKind.HOME)
        val BACK = AfterWord(AfterWordKind.BACK)

        fun folder(id: String): AfterWord = AfterWord(AfterWordKind.FOLDER, folderId = id)

        fun decode(raw: String?): AfterWord? {
            if (raw.isNullOrBlank()) return null
            val value = raw.trim()
            return when {
                value == "stay" -> STAY
                value == "home" -> HOME
                value == "back" -> BACK
                value.startsWith("folder:") -> {
                    val id = value.removePrefix("folder:").trim()
                    if (id.isEmpty()) null else folder(id)
                }
                else -> null
            }
        }
    }
}

data class ButtonFollowUp(
    val after: AfterWord? = null,
    val onHold: AfterWord? = null,
) {
    val isEmpty: Boolean get() = after == null && onHold == null
}
