package com.davidgeorgehope.hopesvoice.data

import com.davidgeorgehope.hopesvoice.board.CoreWords

/**
 * How full the starting board is (#172). Just a preset of which Home buttons are shown; a caregiver can tap
 * "Show a few more words" to grow it, and revealed words stay. Same choices and wording as iOS `StarterBoard`.
 */
enum class StarterBoard(val raw: String, val title: String, val detail: String) {
    /** The first two rows of core words (12). */
    A_FEW_WORDS("aFewWords", "A few words", "The first two rows, about 12 core words."),
    /** All 36 core words, no folders. */
    CORE_WORDS("coreWords", "Core words", "All 36 core words, in their usual spots."),
    /** All 36 core words and the family's folders (the usual Home). */
    CORE_AND_FOLDERS("coreAndFolders", "Core words and folders", "The 36 core words, then the family's folders.");

    companion object {
        fun decode(raw: String?): StarterBoard? = entries.firstOrNull { it.raw == raw }
    }
}

/** What to do with words the child is not ready for yet. Same as iOS `NotReadyStyle`. */
enum class NotReadyStyle(val raw: String, val title: String) {
    /** Off the child's board; the seat is empty (as Hide works). */
    HIDDEN("hidden", "Empty spots"),
    /** Dimmed on the child's board, and not tappable. */
    COMING_SOON("comingSoon", "Coming soon (dimmed)");

    companion object {
        fun decode(raw: String?): NotReadyStyle? = entries.firstOrNull { it.raw == raw }
    }
}

/** Groups of Home buttons a caregiver can reveal one at a time. Same numbers as iOS `StarterVocab`. */
object StarterVocab {
    /** First 12 core words (two rows of six). */
    const val FEW_WORD_COUNT = 12
    /** Next 12, then the last 12, then folders. */
    const val STEP = 12

    /** How many leading Home items a starter board shows. */
    fun shownCount(board: StarterBoard, total: Int): Int = when (board) {
        StarterBoard.A_FEW_WORDS -> minOf(FEW_WORD_COUNT, total)
        StarterBoard.CORE_WORDS -> minOf(CoreWords.WORDS.size, total)
        StarterBoard.CORE_AND_FOLDERS -> total
    }

    /** Ends of each "show a few more" group: 12, 24, 36, then all (folders). */
    fun groupEnds(total: Int): List<Int> {
        val ends = mutableListOf<Int>()
        var end = STEP
        while (end < total) {
            ends += end
            end += STEP
        }
        if (ends.lastOrNull() != total) ends += total
        return ends
    }

    /** The next group end after [currentShown], or null when everything is already shown. */
    fun nextGroupEnd(currentShown: Int, total: Int): Int? = groupEnds(total).firstOrNull { it > currentShown }

    fun board(shownCount: Int, total: Int): StarterBoard = when {
        shownCount <= FEW_WORD_COUNT && shownCount < CoreWords.WORDS.size -> StarterBoard.A_FEW_WORDS
        shownCount <= CoreWords.WORDS.size && shownCount < total -> StarterBoard.CORE_WORDS
        else -> StarterBoard.CORE_AND_FOLDERS
    }
}
