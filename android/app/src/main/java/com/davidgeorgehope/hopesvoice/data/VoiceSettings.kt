package com.davidgeorgehope.hopesvoice.data

import kotlin.math.roundToLong

/**
 * The profile's device voice (#165): which installed voice, and its rate and pitch. Ranges and steps match iOS
 * Settings > Voice (rate 0.5-1.5, pitch 0.7-1.3, steps of 0.05). An empty [voiceId] means the system default voice.
 */
data class VoiceSettings(
    val voiceId: String = "",
    val rate: Double = 1.0,
    val pitch: Double = 1.0,
    /**
     * Buttons speak with the device voice instead of their recorded voice clip (#172), as the iOS Settings choice
     * "Buttons speak with". Off by default: a button with a clip plays it; typed words and phrases use the device voice.
     */
    val buttonsUseDeviceVoice: Boolean = false,
) {
    fun clamped(): VoiceSettings = copy(rate = snap(rate.coerceIn(RATE_MIN, RATE_MAX)), pitch = snap(pitch.coerceIn(PITCH_MIN, PITCH_MAX)))
    fun stepRate(direction: Int): VoiceSettings = copy(rate = rate + STEP * direction).clamped()
    fun stepPitch(direction: Int): VoiceSettings = copy(pitch = pitch + STEP * direction).clamped()

    companion object {
        val DEFAULT = VoiceSettings()
        const val RATE_MIN = 0.5
        const val RATE_MAX = 1.5
        const val PITCH_MIN = 0.7
        const val PITCH_MAX = 1.3
        const val STEP = 0.05
        /** Same sentence as iOS VoiceChoice.sample. */
        const val SAMPLE = "Hi! I want more, please."
        private fun snap(v: Double): Double = (v * 20).roundToLong() / 20.0
    }
}

/** One installed device voice a caregiver can pick. */
data class VoiceOption(val id: String, val label: String)
