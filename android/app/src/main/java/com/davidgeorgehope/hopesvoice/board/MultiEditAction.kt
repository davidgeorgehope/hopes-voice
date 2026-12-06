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
}
