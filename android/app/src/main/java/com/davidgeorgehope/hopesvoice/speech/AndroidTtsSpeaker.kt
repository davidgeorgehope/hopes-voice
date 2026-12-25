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
    private val lock = Any()
    private val pending = mutableListOf<Pair<String, Float>>()
    private val tts: TextToSpeech = TextToSpeech(appContext, this)
    private var player: MediaPlayer? = null
    private val gate = SpeechPlaybackGate<Queued>()

    @Volatile private var voiceSettings = com.davidgeorgehope.hopesvoice.data.VoiceSettings.DEFAULT

    /** Exact string last handed to Android TextToSpeech, for tests and diagnostics (#136). */
    @Volatile var lastUtteranceSpeechString: String? = null
        private set

    /** Current playback generation, exposed for tests verifying stale-step rejection (#154). */
    internal val currentGeneration: Long
        get() = synchronized(lock) { gate.currentGeneration }

    internal val isPlaybackActive: Boolean
        get() = synchronized(lock) { gate.isPlaying }

    internal val pendingQueueSize: Int
        get() = synchronized(lock) { gate.pendingCount }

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
                val next = synchronized(lock) { gate.onUtteranceFinished(utteranceId) }
                if (next != null) startLoop(next)
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                val next = synchronized(lock) { gate.onUtteranceFinished(utteranceId) }
                if (next != null) startLoop(next)
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                val next = synchronized(lock) { gate.onUtteranceFinished(utteranceId) }
                if (next != null) startLoop(next)
            }
        })
        ready.set(true)
        applyVoice(voiceSettings)
        val queuedPending = synchronized(lock) {
            val copy = pending.map { (utterance, volume) -> Queued.Text(utterance, volume) }
            pending.clear()
            copy
        }
        if (queuedPending.isNotEmpty()) {
            enqueue(queuedPending, flush = false)
        }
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
            enqueue(listOf(Queued.Text(spoken, clamped)), flush = flush)
        } else {
            val oldPlayer: MediaPlayer?
            synchronized(lock) {
                if (flush) {
                    pending.clear()
                    gate.stop()
                    oldPlayer = player
                    player = null
                } else {
                    oldPlayer = null
                }
                pending += spoken to clamped
            }
            releasePlayer(oldPlayer)
        }
    }

    override fun playRecording(bytes: ByteArray, volume: Float, flush: Boolean): Boolean {
        if (bytes.isEmpty()) return false
        enqueue(listOf(Queued.Recording(bytes, MessageVolume.clamped(volume))), flush = flush)
        return true
    }

    override fun speakParts(parts: List<SpeechPart>, volume: Float) {
        val clamped = MessageVolume.clamped(volume)
        val items = parts.mapNotNull { part ->
            when (part) {
                is SpeechPart.Text -> part.text.takeIf { it.isNotBlank() }?.let { Queued.Text(spokenText(it), clamped) }
                is SpeechPart.Clip -> if (part.bytes.isNotEmpty()) {
                    Queued.Recording(part.bytes, clamped)
                } else {
                    part.text.takeIf { it.isNotBlank() }?.let { Queued.Text(spokenText(it), clamped) }
                }
                is SpeechPart.Recording -> if (part.bytes.isNotEmpty()) {
                    Queued.Recording(part.bytes, clamped)
                } else {
                    part.text.takeIf { it.isNotBlank() }?.let { Queued.Text(spokenText(it), clamped) }
                }
            }
        }
        if (items.isEmpty()) {
            stop()
            return
        }
        if (!ready.get() && items.all { it is Queued.Text }) {
            val oldPlayer: MediaPlayer?
            synchronized(lock) {
                pending.clear()
                gate.stop()
                oldPlayer = player
                player = null
                items.forEach { item ->
                    val textItem = item as Queued.Text
                    lastUtteranceSpeechString = textItem.value
                    pending += textItem.value to textItem.volume
                }
            }
            releasePlayer(oldPlayer)
            return
        }
        items.firstOrNull { it is Queued.Text }?.let {
            lastUtteranceSpeechString = (it as Queued.Text).value
        }
        enqueue(items, flush = true)
    }

    override fun stop() {
        val oldPlayer: MediaPlayer?
        synchronized(lock) {
            pending.clear()
            gate.stop()
            oldPlayer = player
            player = null
        }
        if (ready.get()) tts.stop()
        releasePlayer(oldPlayer)
    }

    fun shutdown() {
        stop()
        tts.shutdown()
    }

    private fun releasePlayer(media: MediaPlayer?) {
        media ?: return
        runCatching { media.stop() }
        media.release()
    }

    private fun enqueue(items: List<Queued>, flush: Boolean) {
        val oldPlayer: MediaPlayer?
        val started: SpeechPlaybackGate.Started<Queued>?
        synchronized(lock) {
            if (flush) {
                pending.clear()
                oldPlayer = player
                player = null
            } else {
                oldPlayer = null
            }
            started = gate.enqueue(items, flush = flush).second
        }
        if (flush) {
            if (ready.get()) tts.stop()
            releasePlayer(oldPlayer)
        }
        if (started != null) startLoop(started)
    }

    private fun startLoop(initial: SpeechPlaybackGate.Started<Queued>) {
        var current: SpeechPlaybackGate.Started<Queued>? = initial
        while (current != null) {
            val step = current
            current = startStep(step)
        }
    }

    /**
     * Start [step] if its generation is still current. Returns the next step to run immediately
     * only when starting [step] failed synchronously; otherwise completion callbacks advance the queue.
     */
    private fun startStep(step: SpeechPlaybackGate.Started<Queued>): SpeechPlaybackGate.Started<Queued>? {
        val stillCurrent = synchronized(lock) { gate.canStart(step.generation) }
        if (!stillCurrent) return null
        return when (val item = step.item) {
            is Queued.Text -> {
                val spoken = spokenText(item.value)
                val allowed = synchronized(lock) {
                    if (!gate.canStart(step.generation)) {
                        false
                    } else {
                        lastUtteranceSpeechString = spoken
                        true
                    }
                }
                if (!allowed) return null
                if (!ready.get()) {
                    return synchronized(lock) { gate.onFinished(step.generation, step.utteranceId) }
                }
                val params = Bundle()
                params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, item.volume)
                val status = tts.speak(spoken, TextToSpeech.QUEUE_FLUSH, params, step.utteranceId)
                if (status != TextToSpeech.SUCCESS) {
                    synchronized(lock) { gate.onFinished(step.generation, step.utteranceId) }
                } else {
                    null
                }
            }
            is Queued.Recording -> playBytes(step, item.bytes, item.volume)
        }
    }

    private fun playBytes(
        step: SpeechPlaybackGate.Started<Queued>,
        bytes: ByteArray,
        volume: Float,
    ): SpeechPlaybackGate.Started<Queued>? {
        var file: File? = null
        var media: MediaPlayer? = null
        try {
            val ext = when {
                bytes.size >= 4 && bytes.decodeToString(0, 4) == "RIFF" -> "wav"
                // MP3 voice clips (#172): an ID3 tag or an MPEG frame sync.
                bytes.size >= 3 && bytes.decodeToString(0, 3) == "ID3" -> "mp3"
                bytes.size >= 2 && bytes[0] == 0xFF.toByte() && (bytes[1].toInt() and 0xE0) == 0xE0 -> "mp3"
                else -> "m4a"
            }
            val tmpFile = File(appContext.cacheDir, "hopesvoice-play-${UUID.randomUUID()}.$ext")
            file = tmpFile
            tmpFile.writeBytes(bytes)
            val created = MediaPlayer()
            media = created
            created.setDataSource(tmpFile.absolutePath)
            created.setVolume(volume, volume)
            created.setOnCompletionListener {
                val next = synchronized(lock) {
                    if (player === created) player = null
                    gate.onFinished(step.generation, step.utteranceId)
                }
                created.release()
                tmpFile.delete()
                if (next != null) startLoop(next)
            }
            created.setOnErrorListener { _, _, _ ->
                val next = synchronized(lock) {
                    if (player === created) player = null
                    gate.onFinished(step.generation, step.utteranceId)
                }
                created.release()
                tmpFile.delete()
                if (next != null) startLoop(next)
                true
            }
            created.prepare()
            val allowed = synchronized(lock) {
                if (!gate.canStart(step.generation)) {
                    false
                } else {
                    player = created
                    true
                }
            }
            if (!allowed) {
                created.release()
                tmpFile.delete()
                return null
            }
            created.start()
            PerfTrace.end("audio", "route=recording")
            return null
        } catch (_: Exception) {
            media?.release()
            file?.delete()
            return synchronized(lock) {
                if (media != null && player === media) player = null
                gate.onFinished(step.generation, step.utteranceId)
            }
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
