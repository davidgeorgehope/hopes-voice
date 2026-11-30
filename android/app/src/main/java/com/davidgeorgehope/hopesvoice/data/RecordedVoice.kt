package com.davidgeorgehope.hopesvoice.data

import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** A caregiver recording for one button, up to 30 seconds. */
object RecordedVoice {
    const val MAX_DURATION_SECONDS = 30.0

    /** A tiny valid WAV (0.1 s of silence) for tests. */
    fun silentWav(durationSeconds: Double = 0.1, sampleRate: Int = 8_000): ByteArray {
        val samples = maxOf((durationSeconds * sampleRate).toInt(), 1)
        val dataSize = samples * 2
        val out = ByteArrayOutputStream()
        fun ascii(s: String) { out.write(s.toByteArray(Charsets.US_ASCII)) }
        fun le16(v: Int) {
            val buf = ByteBuffer.allocate(2).order(ByteOrder.LITTLE_ENDIAN)
            buf.putShort(v.toShort())
            out.write(buf.array())
        }
        fun le32(v: Int) {
            val buf = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN)
            buf.putInt(v)
            out.write(buf.array())
        }
        ascii("RIFF")
        le32(36 + dataSize)
        ascii("WAVE")
        ascii("fmt ")
        le32(16)
        le16(1)
        le16(1)
        le32(sampleRate)
        le32(sampleRate * 2)
        le16(2)
        le16(16)
        ascii("data")
        le32(dataSize)
        out.write(ByteArray(dataSize))
        return out.toByteArray()
    }
}

interface VoiceStore {
    fun has(slug: String): Boolean
    fun read(slug: String): ByteArray?
    fun write(slug: String, bytes: ByteArray): Boolean
    fun delete(slug: String)
    fun slugs(): List<String>
    fun path(slug: String): String?
}

class MemoryVoiceStore : VoiceStore {
    private val map = mutableMapOf<String, ByteArray>()
    override fun has(slug: String): Boolean = map[slug]?.isNotEmpty() == true
    override fun read(slug: String): ByteArray? = map[slug]?.copyOf()
    override fun write(slug: String, bytes: ByteArray): Boolean {
        if (bytes.isEmpty() || slug.isEmpty()) return false
        map[slug] = bytes.copyOf()
        return true
    }
    override fun delete(slug: String) { map.remove(slug) }
    override fun slugs(): List<String> = map.keys.filter { has(it) }.sorted()
    override fun path(slug: String): String? = if (has(slug)) "memory:$slug" else null
}

class FileVoiceStore(private val assetsDir: File) : VoiceStore {
    private fun dir(slug: String): File = File(assetsDir, AssetStore.safeSlug(slug))
    private fun voiceFile(slug: String): File = File(dir(slug), "voice.m4a")
    private fun markerFile(slug: String): File = File(dir(slug), "voice.marker")

    override fun has(slug: String): Boolean {
        val voice = voiceFile(slug)
        return voice.isFile && voice.length() > 0 && markerFile(slug).isFile
    }

    override fun read(slug: String): ByteArray? {
        if (!has(slug)) return null
        return voiceFile(slug).readBytes()
    }

    override fun write(slug: String, bytes: ByteArray): Boolean {
        if (bytes.isEmpty() || slug.isEmpty()) return false
        val dest = voiceFile(slug)
        dest.parentFile?.mkdirs()
        return try {
            val tmp = File(dest.parentFile, "voice.m4a.tmp")
            tmp.writeBytes(bytes)
            if (dest.exists() && !dest.delete()) return false
            if (!tmp.renameTo(dest)) return false
            markerFile(slug).writeText("local")
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun delete(slug: String) {
        voiceFile(slug).delete()
        markerFile(slug).delete()
    }

    override fun slugs(): List<String> {
        val dir = assetsDir
        if (!dir.isDirectory) return emptyList()
        return dir.listFiles()?.map { it.name }?.filter { has(it) }?.sorted().orEmpty()
    }

    override fun path(slug: String): String? =
        voiceFile(slug).takeIf { has(slug) }?.absolutePath
}
