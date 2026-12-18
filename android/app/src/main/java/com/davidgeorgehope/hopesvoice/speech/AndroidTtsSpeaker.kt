package com.davidgeorgehope.hopesvoice.speech

import android.content.Context
import android.media.MediaPlayer
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.davidgeorgehope.hopesvoice.data.MessageVolume
import com.davidgeorgehope.hopesvoice.diag.PerfTrace
import java.io.File
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

/** On-device text-to-speech and local recordings. Works offline once the system voice is installed. */
class AndroidTtsSpeaker(context: Context) : Speaker, TextToSpeech.OnInitListener {
    private val appContext = context.applicationContext
    private val ready = AtomicBoolean(false)
    private val pending = mutableListOf<Pair<String, Float>>()
    private val tts: TextToSpeech = TextToSpeech(appContext, this)
    private var player: MediaPlayer? = null
    private val queue = ArrayDeque<Queued>()
    private var playing = false

    @Volatile private var voiceSettings = com.davidgeorgehope.hopesvoice.data.VoiceSettings.DEFAULT

    /** Exact string last handed to Android TextToSpeech, for tests and diagnostics (#136). */
    @Volatile var lastUtteranceSpeechString: String? = null
        private set

    private sealed class Queued {
        data class Text(val value: String, val volume: Float) : Queued()
        data class Recording(val bytes: ByteArray, val volume: Float) : Queued()
    }

    override fun onInit(status: Int) {
        if (status != TextToSpeech.SUCCESS) return
        val languageResult = tts.setLanguage(Locale.getDefault())
        if (languageResult == TextToSpeech.LANG_MISSING_DATA ||
            languageResult == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            tts.setLanguage(Locale.US)
        }
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) = PerfTrace.end("audio", "route=tts")
            override fun onDone(utteranceId: String?) {
                playing = false
                playNext()
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                playing = false
                playNext()
            }
        })
        ready.set(true)
        applyVoice(voiceSettings)
        synchronized(pending) {
            pending.forEach { (utterance, volume) -> enqueue(Queued.Text(utterance, volume), flush = false) }
            pending.clear()
        }
        playNext()
    }

    override fun configure(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) {
        if (voice == voiceSettings) return
        voiceSettings = voice
        if (ready.get()) applyVoice(voice)
    }

    /** Rate and pitch 1.0 are the engine's normal speed and pitch; an unknown voice id keeps the default voice. */
    private fun applyVoice(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) {
        tts.setSpeechRate(voice.rate.toFloat())
        tts.setPitch(voice.pitch.toFloat())
        val chosen = if (voice.voiceId.isEmpty()) null else try {
            tts.voices?.firstOrNull { it.name == voice.voiceId }
        } catch (_: Exception) { null }
        if (chosen != null) tts.voice = chosen else tts.defaultVoice?.let { tts.voice = it }
    }

    override fun voices(): List<com.davidgeorgehope.hopesvoice.data.VoiceOption> {
        if (!ready.get()) return emptyList()
        val all = try { tts.voices.orEmpty() } catch (_: Exception) { emptySet() }
        val lang = Locale.getDefault().language
        return all
            .filter { !it.isNetworkConnectionRequired && it.locale.language == lang && it.features?.contains("notInstalled") != true }
            .sortedWith(compareBy({ it.locale.toLanguageTag() }, { it.name }))
            .map { v -> com.davidgeorgehope.hopesvoice.data.VoiceOption(v.name, "${v.locale.displayName} · ${v.name.substringAfterLast('-').ifEmpty { v.name }}") }
    }

    override fun speak(text: String, volume: Float, flush: Boolean) {
        if (text.isBlank()) return
        val spoken = spokenText(text)
        lastUtteranceSpeechString = spoken
        val clamped = MessageVolume.clamped(volume)
        if (ready.get()) {
            enqueue(Queued.Text(spoken, clamped), flush = flush)
        } else {
            synchronized(pending) { pending += spoken to clamped }
        }
    }

    override fun playRecording(bytes: ByteArray, volume: Float, flush: Boolean): Boolean {
        if (bytes.isEmpty()) return false
        enqueue(Queued.Recording(bytes, MessageVolume.clamped(volume)), flush = flush)
        return true
    }

    override fun stop() {
        synchronized(pending) { pending.clear() }
        synchronized(queue) { queue.clear() }
        playing = false
        if (ready.get()) tts.stop()
        player?.let {
            runCatching { it.stop() }
            it.release()
        }
        player = null
    }

    fun shutdown() {
        stop()
        tts.shutdown()
    }

    private fun enqueue(item: Queued, flush: Boolean) {
        synchronized(queue) {
            if (flush) {
                queue.clear()
                if (ready.get()) tts.stop()
                player?.let {
                    runCatching { it.stop() }
                    it.release()
                }
                player = null
                playing = false
            }
            queue.addLast(item)
        }
        playNext()
    }

    @Synchronized
    private fun playNext() {
        if (playing) return
        val item = synchronized(queue) { if (queue.isEmpty()) null else queue.removeFirst() } ?: return
        playing = true
        when (item) {
            is Queued.Text -> {
                val spoken = spokenText(item.value)
                lastUtteranceSpeechString = spoken
                if (!ready.get()) {
                    playing = false
                    return
                }
                val params = Bundle()
                params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, item.volume)
                tts.speak(spoken, TextToSpeech.QUEUE_FLUSH, params, item.value)
            }
            is Queued.Recording -> playBytes(item.bytes, item.volume)
        }
    }

    private fun playBytes(bytes: ByteArray, volume: Float) {
        try {
            val ext = when {
                bytes.size >= 4 && bytes.decodeToString(0, 4) == "RIFF" -> "wav"
                // MP3 voice clips (#172): an ID3 tag or an MPEG frame sync.
                bytes.size >= 3 && bytes.decodeToString(0, 3) == "ID3" -> "mp3"
                bytes.size >= 2 && bytes[0] == 0xFF.toByte() && (bytes[1].toInt() and 0xE0) == 0xE0 -> "mp3"
                else -> "m4a"
            }
            val file = File(appContext.cacheDir, "hopesvoice-play-${UUID.randomUUID()}.$ext")
            file.writeBytes(bytes)
            val media = MediaPlayer()
            media.setDataSource(file.absolutePath)
            media.setVolume(volume, volume)
            media.setOnCompletionListener {
                playing = false
                media.release()
                if (player === media) player = null
                file.delete()
                playNext()
            }
            media.setOnErrorListener { _, _, _ ->
                playing = false
                media.release()
                if (player === media) player = null
                file.delete()
                playNext()
                true
            }
            media.prepare()
            player = media
            media.start()
            PerfTrace.end("audio", "route=recording")
        } catch (_: Exception) {
            playing = false
            playNext()
        }
    }

    companion object {
        /**
         * Text sent to TextToSpeech for a lone pronoun I (#136). A bare capital "I" is
         * otherwise announced as "capital I" by device voices. The tile and message bar
         * still display "I"; longer phrases containing "I" are left unchanged.
         */
        const val SPOKEN_PRONOUN_I = "eye"

        fun isLonePronounI(text: String): Boolean = text.trim() == "I"

        fun spokenText(text: String): String = if (isLonePronounI(text)) SPOKEN_PRONOUN_I else text
    }
}
