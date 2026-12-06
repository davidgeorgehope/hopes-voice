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

    override fun stop() = inner.stop()
    override fun configure(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) = inner.configure(voice)
    override fun voices() = inner.voices()
}
