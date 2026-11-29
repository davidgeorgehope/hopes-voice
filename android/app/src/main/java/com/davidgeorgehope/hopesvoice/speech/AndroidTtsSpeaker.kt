package com.davidgeorgehope.hopesvoice.speech

import android.content.Context
import android.speech.tts.TextToSpeech
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean

/** On-device text-to-speech. Works offline once the system voice is installed. */
class AndroidTtsSpeaker(context: Context) : Speaker, TextToSpeech.OnInitListener {
    private val ready = AtomicBoolean(false)
    private val pending = mutableListOf<String>()
    private val tts: TextToSpeech = TextToSpeech(context.applicationContext, this)

    override fun onInit(status: Int) {
        if (status != TextToSpeech.SUCCESS) return
        val languageResult = tts.setLanguage(Locale.getDefault())
        if (languageResult == TextToSpeech.LANG_MISSING_DATA ||
            languageResult == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            tts.setLanguage(Locale.US)
        }
        ready.set(true)
        synchronized(pending) {
            pending.forEach { utterance ->
                tts.speak(utterance, TextToSpeech.QUEUE_ADD, null, utterance)
            }
            pending.clear()
        }
    }

    override fun speak(text: String) {
        if (text.isBlank()) return
        if (ready.get()) {
            tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, text)
        } else {
            synchronized(pending) { pending += text }
        }
    }

    override fun stop() {
        synchronized(pending) { pending.clear() }
        if (ready.get()) tts.stop()
    }

    fun shutdown() {
        stop()
        tts.shutdown()
    }
}
