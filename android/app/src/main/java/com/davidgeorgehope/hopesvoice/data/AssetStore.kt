package com.davidgeorgehope.hopesvoice.data

import java.io.File

/**
 * On-device cache for button pictures, button voice clips (the server's or the bundled starter MP3s, #172) and the
 * last board snapshot that loaded from the API. Pure JVM so unit tests can use a temp directory.
 */
class AssetStore(root: File) {
    val root: File = root.also { it.mkdirs() }

    private val assetsDir = File(this.root, "assets")
    private val boardsFile = File(this.root, "boards.json")

    fun imageFile(slug: String): File =
        File(File(assetsDir, safeSlug(slug)), "image.png")

    fun hasImage(slug: String): Boolean {
        val file = imageFile(slug)
        return file.isFile && file.length() > 0
    }

    fun readImage(slug: String): ByteArray? {
        val file = imageFile(slug)
        if (!file.isFile || file.length() == 0L) return null
        return file.readBytes()
    }

    fun writeImage(slug: String, bytes: ByteArray): Boolean {
        if (bytes.isEmpty()) return false
        val dest = imageFile(slug)
        dest.parentFile?.mkdirs()
        val tmp = File(dest.parentFile, "image.png.tmp")
        return try {
            tmp.writeBytes(bytes)
            if (dest.exists() && !dest.delete()) return false
            tmp.renameTo(dest)
        } catch (_: Exception) {
            tmp.delete()
            false
        }
    }

    /** The word's voice clip (MP3), as iOS AssetCache audioURL. Caregiver recordings live apart, in [FileVoiceStore]. */
    fun audioFile(slug: String): File =
        File(File(assetsDir, safeSlug(slug)), "audio.mp3")

    fun hasAudio(slug: String): Boolean {
        val file = audioFile(slug)
        return file.isFile && file.length() > 0
    }

    fun readAudio(slug: String): ByteArray? {
        val file = audioFile(slug)
        if (!file.isFile || file.length() == 0L) return null
        return file.readBytes()
    }

    fun writeAudio(slug: String, bytes: ByteArray): Boolean {
        if (bytes.isEmpty()) return false
        val dest = audioFile(slug)
        dest.parentFile?.mkdirs()
        val tmp = File(dest.parentFile, "audio.mp3.tmp")
        return try {
            tmp.writeBytes(bytes)
            if (dest.exists() && !dest.delete()) return false
            tmp.renameTo(dest)
        } catch (_: Exception) {
            tmp.delete()
            false
        }
    }

    fun imagePath(slug: String): String? =
        imageFile(slug).takeIf { it.isFile && it.length() > 0 }?.absolutePath

    fun imagePaths(): Map<String, String> {
        val dir = assetsDir
        if (!dir.isDirectory) return emptyMap()
        val result = mutableMapOf<String, String>()
        dir.listFiles()?.forEach { folder ->
            val image = File(folder, "image.png")
            if (folder.isDirectory && image.isFile && image.length() > 0) {
                result[folder.name] = image.absolutePath
            }
        }
        return result
    }

    fun saveBoard(board: BoardResponse) {
        val existing = loadBoardFile().toMutableMap()
        existing[boardKey(board.folderId)] = BoardJson.encodeBoard(board)
        val obj = existing.entries.joinToString(prefix = "{\n", postfix = "\n}", separator = ",\n") { (key, json) ->
            "  ${jsonString(key)}: $json"
        }
        val tmp = File(boardsFile.parentFile, "boards.json.tmp")
        tmp.writeText(obj)
        if (boardsFile.exists()) boardsFile.delete()
        tmp.renameTo(boardsFile)
    }

    fun loadBoard(folderId: String?): BoardResponse? {
        val json = loadBoardFile()[boardKey(folderId)] ?: return null
        return try {
            BoardJson.decodeBoard(json)
        } catch (_: Exception) {
            null
        }
    }

    private fun loadBoardFile(): Map<String, String> {
        if (!boardsFile.isFile) return emptyMap()
        val text = boardsFile.readText()
        val rootEl = try {
            BoardJson.json.parseToJsonElement(text)
        } catch (_: Exception) {
            return emptyMap()
        }
        val obj = rootEl as? kotlinx.serialization.json.JsonObject ?: return emptyMap()
        return obj.mapValues { it.value.toString() }
    }

    companion object {
        fun boardKey(folderId: String?): String =
            folderId?.takeIf { it.isNotBlank() } ?: ROOT_KEY

        const val ROOT_KEY = "__root__"

        fun safeSlug(slug: String): String {
            val cleaned = slug.replace(Regex("[^A-Za-z0-9._-]"), "_")
            return cleaned.ifBlank { "_" }
        }

        private fun jsonString(value: String): String =
            kotlinx.serialization.json.JsonPrimitive(value).toString()
    }
}
