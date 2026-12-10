package com.davidgeorgehope.hopesvoice.diag

import com.davidgeorgehope.hopesvoice.speech.Speaker

/** Logs every utterance to [SpeakTrace] and starts the tap-to-audio clock, then hands it on unchanged. */
class TracingSpeaker(private val inner: Speaker) : Speaker {
    override fun speak(text: String, volume: Float, flush: Boolean) {
        if (text.isNotBlank()) {
            PerfTrace.begin("audio")
            SpeakTrace.log("utterance text=$text")
        }
        inner.speak(text, volume, flush)
    }

    override fun playRecording(bytes: ByteArray, volume: Float, flush: Boolean): Boolean {
        val played = inner.playRecording(bytes, volume, flush)
        if (played) {
            PerfTrace.begin("audio")
            SpeakTrace.log("recording bytes=${bytes.size}")
        }
        return played
    }

    override fun playClip(bytes: ByteArray, text: String, volume: Float, flush: Boolean): Boolean {
        val played = inner.playClip(bytes, text, volume, flush)
        if (played) {
            PerfTrace.begin("audio")
            SpeakTrace.log("clip text=$text")
        }
        return played
    }

    /** One line for the whole message, as the iOS speak-strip lines read; the parts go to [inner] untraced. */
    override fun speakParts(parts: List<com.davidgeorgehope.hopesvoice.speech.SpeechPart>, volume: Float) {
        val sentence = parts.joinToString(" ") { it.text }.trim()
        if (sentence.isNotEmpty()) {
            PerfTrace.begin("audio")
            SpeakTrace.log("utterance text=$sentence")
        }
        inner.speakParts(parts, volume)
    }

    override fun stop() = inner.stop()
    override fun configure(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) = inner.configure(voice)
    override fun voices() = inner.voices()
}
