package com.davidgeorgehope.hopesvoice.data

/** Message bar look (#169): the full bar with Speak, Backspace and Clear, or the thin solid blue bar. */
enum class MessageBarStyle {
    STANDARD,
    COMPACT_BLUE;

    fun encode(): String = when (this) {
        STANDARD -> "standard"
        COMPACT_BLUE -> "compactBlue"
    }

    companion object {
        const val COMPACT_BAR_HEX = "0000CB"
        fun decode(raw: String?): MessageBarStyle = entries.firstOrNull { it.encode() == raw } ?: STANDARD
    }
}

/** Board background (#169). Null means the app's own cream canvas. */
data class BoardLook(
    val backgroundHex: String? = null,
    val barStyle: MessageBarStyle = MessageBarStyle.STANDARD,
) {
    companion object {
        /** Same choices and order as iOS BoardBackgroundPalette: dark first, then light, low-glare colors. */
        val SWATCHES: List<Pair<String, String>> = listOf(
            "000000" to "Black",
            "2B2B2B" to "Charcoal",
            "FFFFFF" to "White",
            "F2F2F2" to "Light gray",
            "FCFCF7" to "Cream",
            "E8F1FB" to "Light blue",
            "FFF6D6" to "Light yellow",
        )

        /** Six upper-case hex digits without "#", or null when the text is not a color. */
        fun normalized(raw: String): String? = WordClass.stripHash(raw)
    }
}
