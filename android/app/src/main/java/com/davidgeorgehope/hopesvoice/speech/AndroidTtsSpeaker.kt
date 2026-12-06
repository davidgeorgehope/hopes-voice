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
        synchronized(pending) {
            pending.forEach { (utterance, volume) -> enqueue(Queued.Text(utterance, volume), flush = false) }
            pending.clear()
        }
        playNext()
    }

    override fun speak(text: String, volume: Float, flush: Boolean) {
        if (text.isBlank()) return
        val clamped = MessageVolume.clamped(volume)
        if (ready.get()) {
            enqueue(Queued.Text(text, clamped), flush = flush)
        } else {
            synchronized(pending) { pending += text to clamped }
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
                if (!ready.get()) {
                    playing = false
                    return
                }
                val params = Bundle()
                params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, item.volume)
                tts.speak(item.value, TextToSpeech.QUEUE_FLUSH, params, item.value)
            }
            is Queued.Recording -> playBytes(item.bytes, item.volume)
        }
    }

    private fun playBytes(bytes: ByteArray, volume: Float) {
        try {
            val ext = if (bytes.size >= 4 && bytes.decodeToString(0, 4) == "RIFF") "wav" else "m4a"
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
}
