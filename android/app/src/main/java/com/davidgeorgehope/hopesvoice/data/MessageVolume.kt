package com.davidgeorgehope.hopesvoice.data

/** Soft, Normal, or Loud for the next spoken message. Loud never goes past a hearing cap. */
enum class MessageVolume {
    SOFT,
    NORMAL,
    LOUD,
    ;

    val title: String
        get() = when (this) {
            SOFT -> "Soft"
            NORMAL -> "Normal"
            LOUD -> "Loud"
        }

    /** Output 0...1. Soft is quieter than today; Normal is a clear middle; Loud is the cap. */
    val output: Float
        get() = when (this) {
            SOFT -> 0.30f
            NORMAL -> 0.70f
            LOUD -> HEARING_CAP
        }

    fun encode(): String = name.lowercase()

    companion object {
        const val HEARING_CAP = 1.0f

        fun clamped(value: Float): Float = minOf(maxOf(value, 0f), HEARING_CAP)

        fun decode(raw: String?): MessageVolume = when (raw?.trim()?.lowercase()) {
            "soft" -> SOFT
            "loud" -> LOUD
            else -> NORMAL
        }
    }
}
