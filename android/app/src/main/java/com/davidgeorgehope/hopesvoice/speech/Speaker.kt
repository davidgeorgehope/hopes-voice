package com.davidgeorgehope.hopesvoice.speech

/** Speaks text with the on-device voice. The app never calls an AI provider. */
interface Speaker {
    fun speak(text: String) = speak(text, volume = 1f, flush = true)
    fun speak(text: String, volume: Float, flush: Boolean = true)
    fun stop()
    /** Play a caregiver recording. Returns false when this speaker cannot play bytes. */
    fun playRecording(bytes: ByteArray, volume: Float = 1f, flush: Boolean = true): Boolean = false
    /** Play a button's voice clip (the server's or bundled starter MP3, #172) that says [text]. False when it cannot. */
    fun playClip(bytes: ByteArray, text: String, volume: Float = 1f, flush: Boolean = true): Boolean = playRecording(bytes, volume, flush)
    /**
     * Speak a whole message in order, as iOS speakSequence: each part plays after the one before. A part whose clip or
     * recording cannot play is spoken by the device voice instead.
     */
    fun speakParts(parts: List<SpeechPart>, volume: Float = 1f) {
        parts.forEachIndexed { index, part ->
            val flush = index == 0
            val played = when (part) {
                is SpeechPart.Text -> false
                is SpeechPart.Clip -> playClip(part.bytes, part.text, volume, flush)
                is SpeechPart.Recording -> playRecording(part.bytes, volume, flush)
            }
            if (!played) speak(part.text, volume, flush)
        }
    }
    /** Use this voice, rate and pitch from now on (#165). */
    fun configure(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) {}
    /** Installed voices a caregiver can pick; empty when the speaker cannot list them. */
    fun voices(): List<com.davidgeorgehope.hopesvoice.data.VoiceOption> = emptyList()
}

/** One piece of a spoken message: device-voice text, a button's voice clip, or a caregiver recording. */
sealed class SpeechPart {
    abstract val text: String
    data class Text(override val text: String) : SpeechPart()
    class Clip(val bytes: ByteArray, override val text: String) : SpeechPart()
    class Recording(val bytes: ByteArray, override val text: String) : SpeechPart()
}

data class SpokenEvent(
    val text: String,
    val volume: Float = 1f,
    val recording: Boolean = false,
    /** A button's voice clip played; [text] is the word it says. */
    val clip: Boolean = false,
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

    override fun playClip(bytes: ByteArray, text: String, volume: Float, flush: Boolean): Boolean {
        if (bytes.isEmpty()) return false
        spoken += text
        events += SpokenEvent(text = text, volume = volume, clip = true)
        return true
    }

    override fun stop() = Unit
}
