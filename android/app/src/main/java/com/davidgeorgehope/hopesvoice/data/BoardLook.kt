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
        /** iOS default profile uses the solid blue bar. */
        val DEFAULT = COMPACT_BLUE
        fun decode(raw: String?, fallback: MessageBarStyle = DEFAULT): MessageBarStyle = entries.firstOrNull { it.encode() == raw } ?: fallback
    }
}

/** Board background and message bar style (#169). Defaults match the iOS default profile: black canvas, solid blue bar. */
data class BoardLook(
    val backgroundHex: String = DEFAULT_BACKGROUND,
    val barStyle: MessageBarStyle = MessageBarStyle.DEFAULT,
) {
    companion object {
        const val DEFAULT_BACKGROUND = "000000"
        /** iOS ProfileSettings.fromImport: an imported board with no background gets the cream canvas. */
        const val IMPORT_FALLBACK_BACKGROUND = "E8DBC2"

        /** iOS ProfileSettings.colorNameToHex: black, white, or a hex. */
        fun colorName(name: String?): String? = when (name?.trim()?.lowercase()) {
            null, "" -> null
            "black" -> "000000"
            "white" -> "FFFFFF"
            else -> normalized(name)
        }

        /**
         * The look an imported board brings, as iOS ProfileSettings.fromImport: its background (cream when absent), and
         * its bar style (standard when absent, unless the bar looks like the solid blue one).
         */
        fun fromImport(background: String?, barStyle: String?, barBackground: String?, extra: Map<String, String>): BoardLook {
            val compact = barStyle == null && (
                WordClass.stripHash(barBackground) == MessageBarStyle.COMPACT_BAR_HEX ||
                    extra["messageBarLook"]?.lowercase()?.let { "0000cb" in it || "delete" in it } == true ||
                    extra["textBelowImages"]?.lowercase() == "false"
                )
            return BoardLook(
                backgroundHex = normalized(background ?: "") ?: colorName(extra["backgroundColor"]) ?: IMPORT_FALLBACK_BACKGROUND,
                barStyle = if (compact) MessageBarStyle.COMPACT_BLUE else MessageBarStyle.decode(barStyle, MessageBarStyle.STANDARD),
            )
        }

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
