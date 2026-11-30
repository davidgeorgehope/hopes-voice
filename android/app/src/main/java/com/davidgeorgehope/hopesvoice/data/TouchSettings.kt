package com.davidgeorgehope.hopesvoice.data

/**
 * Caregiver touch settings for one profile. Nil or 0 for the waits means the
 * usual immediate tap, with every tap counting.
 */
data class TouchSettings(
    val holdToSelectSeconds: Double? = null,
    val ignoreRepeatSeconds: Double? = null,
    val afterWord: AfterWord = AfterWord.STAY,
) {
    val resolvedHoldToSelectSeconds: Double get() = holdToSelectSeconds ?: 0.0
    val resolvedIgnoreRepeatSeconds: Double get() = ignoreRepeatSeconds ?: 0.0
    val usesHoldToSelect: Boolean get() = resolvedHoldToSelectSeconds > 0
    val usesIgnoreRepeat: Boolean get() = resolvedIgnoreRepeatSeconds > 0

    companion object {
        val DEFAULT = TouchSettings()
        val HOLD_TO_SELECT_CHOICES: List<Double> = listOf(0.0, 0.2, 0.5, 1.0, 2.0, 3.0)
        val IGNORE_REPEAT_CHOICES: List<Double> = listOf(0.0, 0.5, 1.0, 1.5, 2.0)
    }
}

/**
 * Ignore repeated taps (tremor / bounce). An ignored tap does nothing and
 * does not restart the wait.
 */
class RepeatTapGuard {
    private var lastAcceptedAtMs: Long? = null

    fun accept(nowMs: Long, waitSeconds: Double): Boolean {
        val waitMs = (waitSeconds * 1000).toLong()
        if (waitMs > 0) {
            val last = lastAcceptedAtMs
            if (last != null && nowMs - last < waitMs) return false
        }
        lastAcceptedAtMs = nowMs
        return true
    }

    fun reset() {
        lastAcceptedAtMs = null
    }
}
