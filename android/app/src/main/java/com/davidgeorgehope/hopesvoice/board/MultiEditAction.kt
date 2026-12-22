package com.davidgeorgehope.hopesvoice.board

/** Multi-edit bar actions in Edit (#168). */
sealed interface MultiEditAction {
    data object Start : MultiEditAction
    data object Done : MultiEditAction
    data object SelectAll : MultiEditAction
    data object Hide : MultiEditAction
    data object Show : MultiEditAction
    data class Color(val hex: String) : MultiEditAction
    data object Undo : MultiEditAction
    data class Move(val folderId: String?) : MultiEditAction
    data object Copy : MultiEditAction
    data object Paste : MultiEditAction
}

/** A button copied with multi-edit Copy (#175), ready to paste into another folder or profile. */
data class ClipboardItem(
    val slug: String,
    val isFolder: Boolean,
    val word: String,
    val imageUrl: String = "",
    val audioUrl: String = "",
    val style: com.davidgeorgehope.hopesvoice.data.CellStyle? = null,
    val label: String? = null,
    val speak: String? = null,
    val followUp: com.davidgeorgehope.hopesvoice.data.ButtonFollowUp? = null,
)
