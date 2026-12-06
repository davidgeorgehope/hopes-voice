package com.davidgeorgehope.hopesvoice.speech

/** Speaks text with the on-device voice. The app never calls an AI provider. */
interface Speaker {
    fun speak(text: String) = speak(text, volume = 1f, flush = true)
    fun speak(text: String, volume: Float, flush: Boolean = true)
    fun stop()
    /** Play a caregiver recording. Returns false when this speaker cannot play bytes. */
    fun playRecording(bytes: ByteArray, volume: Float = 1f, flush: Boolean = true): Boolean = false
    /** Use this voice, rate and pitch from now on (#165). */
    fun configure(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) {}
    /** Installed voices a caregiver can pick; empty when the speaker cannot list them. */
    fun voices(): List<com.davidgeorgehope.hopesvoice.data.VoiceOption> = emptyList()
}

data class SpokenEvent(
    val text: String,
    val volume: Float = 1f,
    val recording: Boolean = false,
)

class RecordingSpeaker : Speaker {
    var voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings = com.davidgeorgehope.hopesvoice.data.VoiceSettings.DEFAULT
        private set
    override fun configure(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) { this.voice = voice }
    val spoken: MutableList<String> = mutableListOf()
    val events: MutableList<SpokenEvent> = mutableListOf()

    override fun speak(text: String, volume: Float, flush: Boolean) {
        if (text.isBlank()) return
        spoken += text
        events += SpokenEvent(text = text, volume = volume, recording = false)
    }

    override fun playRecording(bytes: ByteArray, volume: Float, flush: Boolean): Boolean {
        if (bytes.isEmpty()) return false
        val label = "recording:${bytes.size}"
        spoken += label
        events += SpokenEvent(text = label, volume = volume, recording = true)
        return true
    }

    override fun stop() = Unit
}
