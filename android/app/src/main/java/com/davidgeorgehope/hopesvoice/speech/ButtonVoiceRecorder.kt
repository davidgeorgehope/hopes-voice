package com.davidgeorgehope.hopesvoice.speech

import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import com.davidgeorgehope.hopesvoice.data.RecordedVoice
import java.io.File

/**
 * Records a local button voice as AAC in an MPEG-4 container, capped at 30 seconds.
 * Playback uses the same bytes the VoiceStore keeps on disk.
 */
class ButtonVoiceRecorder(private val context: Context) {
    private var recorder: MediaRecorder? = null
    private var file: File? = null
    var isRecording: Boolean = false
        private set

    fun start(): Boolean {
        cancel()
        val dest = File(context.cacheDir, "voice-record-${System.currentTimeMillis()}.m4a")
        dest.parentFile?.mkdirs()
        val rec = if (Build.VERSION.SDK_INT >= 31) {
            MediaRecorder(context)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        return try {
            rec.setAudioSource(MediaRecorder.AudioSource.MIC)
            rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setAudioEncodingBitRate(96_000)
            rec.setAudioSamplingRate(44_100)
            rec.setOutputFile(dest.absolutePath)
            rec.setMaxDuration((RecordedVoice.MAX_DURATION_SECONDS * 1000).toInt())
            rec.prepare()
            rec.start()
            recorder = rec
            file = dest
            isRecording = true
            true
        } catch (_: Exception) {
            rec.release()
            dest.delete()
            false
        }
    }

    fun stop(): ByteArray? {
        val dest = file
        val rec = recorder
        isRecording = false
        recorder = null
        file = null
        return try {
            rec?.stop()
            rec?.release()
            dest?.takeIf { it.exists() }?.readBytes()?.takeIf { it.isNotEmpty() }
        } catch (_: Exception) {
            null
        } finally {
            dest?.delete()
        }
    }

    fun cancel() {
        isRecording = false
        try {
            recorder?.release()
        } catch (_: Exception) {
        }
        recorder = null
        file?.delete()
        file = null
    }
}
