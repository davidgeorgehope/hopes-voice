package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.security.MessageDigest
import java.time.Instant
import java.util.Base64

const val FOLDER_SHARE_FORMAT = "hopesvoice.folder/v1"

enum class FolderPictureKind {
    FAMILY,
    APP,
    ;

    fun encode(): String = if (this == FAMILY) "family" else "app"

    companion object {
        fun decode(raw: String?): FolderPictureKind =
            if (raw == "family") FAMILY else APP
    }
}

data class ShareFolder(
    val id: String,
    val name: String,
    val parentId: String? = null,
    val memberSlugs: List<String> = emptyList(),
    val imageURL: String? = null,
)

data class ShareCard(
    val word: String,
    val slug: String,
    val imageURL: String = "",
    val audioURL: String = "",
    val createdAt: String? = null,
)

data class FolderShare(
    val format: String = FOLDER_SHARE_FORMAT,
    val createdAt: String = Instant.now().toString(),
    val folderName: String,
    val folders: List<ShareFolder>,
    val cards: List<ShareCard>,
    val pictures: Map<String, ByteArray> = emptyMap(),
    val pictureSHA: Map<String, String> = emptyMap(),
    val pictureKinds: Map<String, FolderPictureKind> = emptyMap(),
    val recordings: Map<String, ByteArray> = emptyMap(),
    val recordingSHA: Map<String, String> = emptyMap(),
    val labels: Map<String, String> = emptyMap(),
)

data class FolderSharePreview(
    val folderName: String,
    val buttonCount: Int,
    val nestedFolderCount: Int,
    val familyPhotoCount: Int,
    val appPictureCount: Int,
    val recordingCount: Int,
) {
    val summary: String
        get() {
            val parts = mutableListOf<String>()
            parts += if (buttonCount == 1) "1 button" else "$buttonCount buttons"
            if (nestedFolderCount == 1) parts += "1 folder inside"
            else if (nestedFolderCount > 1) parts += "$nestedFolderCount folders inside"
            if (familyPhotoCount == 1) parts += "1 family photo"
            else if (familyPhotoCount > 1) parts += "$familyPhotoCount family photos"
            if (appPictureCount == 1) parts += "1 picture made by the app"
            else if (appPictureCount > 1) parts += "$appPictureCount pictures made by the app"
            if (recordingCount == 1) parts += "1 recording"
            else if (recordingCount > 1) parts += "$recordingCount recordings"
            return parts.joinToString(". ") + "."
        }
}

sealed class FolderShareException(message: String) : Exception(message) {
    object NotAFolderShare : FolderShareException("That file is not a shared folder.")
    object FolderNotFound : FolderShareException("Open a folder first, then share it.")
    class MissingPicture(slug: String) : FolderShareException("The shared folder is damaged: the picture for “$slug” is missing.")
    class MissingRecording(slug: String) : FolderShareException("The shared folder is damaged: the recording for “$slug” is missing.")
    class PictureHashMismatch(slug: String) : FolderShareException("The shared folder is damaged: the picture for “$slug” does not match.")
    class RecordingHashMismatch(slug: String) : FolderShareException("The shared folder is damaged: the recording for “$slug” does not match.")
}

data class AppliedFolderShare(
    val share: FolderShare,
    val idMap: Map<String, String>,
    val addedFolders: List<AddedFolder>,
    val addedWords: List<AddedWord>,
    val pictures: Map<String, ByteArray>,
)

object FolderShareIO {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    fun sha256(data: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(data)
        return digest.joinToString("") { b -> "%02x".format(b) }
    }

    fun fileName(folderName: String): String {
        val cleaned = folderName.map { ch -> if (ch.isLetterOrDigit() || ch == '-' || ch == '_') ch else '-' }
            .joinToString("")
            .trim('-')
            .ifEmpty { "folder" }
        return "HopesVoice-$cleaned.json"
    }

    fun preview(share: FolderShare): FolderSharePreview {
        val rootName = share.folders.firstOrNull()?.name ?: share.folderName
        return FolderSharePreview(
            folderName = rootName,
            buttonCount = share.cards.size,
            nestedFolderCount = maxOf(0, share.folders.size - 1),
            familyPhotoCount = share.pictureKinds.values.count { it == FolderPictureKind.FAMILY },
            appPictureCount = share.pictureKinds.values.count { it == FolderPictureKind.APP },
            recordingCount = share.recordingSHA.size,
        )
    }

    fun validate(share: FolderShare) {
        if (share.format != FOLDER_SHARE_FORMAT || share.folders.isEmpty()) {
            throw FolderShareException.NotAFolderShare
        }
        for ((slug, sha) in share.pictureSHA) {
            val data = share.pictures[sha] ?: throw FolderShareException.MissingPicture(slug)
            if (sha256(data) != sha) throw FolderShareException.PictureHashMismatch(slug)
        }
        for ((slug, sha) in share.recordingSHA) {
            val data = share.recordings[sha] ?: throw FolderShareException.MissingRecording(slug)
            if (sha256(data) != sha) throw FolderShareException.RecordingHashMismatch(slug)
        }
    }

    fun encode(share: FolderShare): String {
        fun b64(map: Map<String, ByteArray>) = JsonObject(
            map.mapValues { JsonPrimitive(Base64.getEncoder().encodeToString(it.value)) },
        )
        fun strings(map: Map<String, String>) = JsonObject(map.mapValues { JsonPrimitive(it.value) })
        val folders = JsonArray(
            share.folders.map { folder ->
                JsonObject(
                    buildMap {
                        put("id", JsonPrimitive(folder.id))
                        put("name", JsonPrimitive(folder.name))
                        put("parentId", folder.parentId?.let { JsonPrimitive(it) } ?: JsonNull)
                        put("memberSlugs", JsonArray(folder.memberSlugs.map { JsonPrimitive(it) }))
                        folder.imageURL?.let { put("imageURL", JsonPrimitive(it)) }
                    },
                )
            },
        )
        val cards = JsonArray(
            share.cards.map { card ->
                JsonObject(
                    buildMap {
                        put("word", JsonPrimitive(card.word))
                        put("slug", JsonPrimitive(card.slug))
                        put("image_url", JsonPrimitive(card.imageURL))
                        put("audio_url", JsonPrimitive(card.audioURL))
                        card.createdAt?.let { put("created_at", JsonPrimitive(it)) }
                    },
                )
            },
        )
        val kinds = JsonObject(share.pictureKinds.mapValues { JsonPrimitive(it.value.encode()) })
        return JsonObject(
            mapOf(
                "format" to JsonPrimitive(share.format),
                "createdAt" to JsonPrimitive(share.createdAt),
                "folderName" to JsonPrimitive(share.folderName),
                "folders" to folders,
                "cards" to cards,
                "pictures" to b64(share.pictures),
                "pictureSHA" to strings(share.pictureSHA),
                "pictureKinds" to kinds,
                "recordings" to b64(share.recordings),
                "recordingSHA" to strings(share.recordingSHA),
                "labels" to strings(share.labels),
            ),
        ).toString()
    }

    fun decode(text: String): FolderShare {
        val obj = try {
            json.parseToJsonElement(text).jsonObject
        } catch (_: Exception) {
            throw FolderShareException.NotAFolderShare
        }
        val format = obj["format"]?.jsonPrimitive?.contentOrNull
        val folders = (obj["folders"] as? JsonArray)?.mapNotNull { el ->
            val f = el as? JsonObject ?: return@mapNotNull null
            ShareFolder(
                id = f["id"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null,
                name = f["name"]?.jsonPrimitive?.contentOrNull ?: "",
                parentId = (f["parentId"] as? JsonPrimitive)?.contentOrNull,
                memberSlugs = f["memberSlugs"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty(),
                imageURL = (f["imageURL"] as? JsonPrimitive)?.contentOrNull,
            )
        }.orEmpty()
        if (format != FOLDER_SHARE_FORMAT || folders.isEmpty()) throw FolderShareException.NotAFolderShare
        val cards = (obj["cards"] as? JsonArray)?.mapNotNull { el ->
            val c = el as? JsonObject ?: return@mapNotNull null
            ShareCard(
                word = c["word"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null,
                slug = c["slug"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null,
                imageURL = c["image_url"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                audioURL = c["audio_url"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                createdAt = c["created_at"]?.jsonPrimitive?.contentOrNull,
            )
        }.orEmpty()
        fun bytes(key: String): Map<String, ByteArray> {
            val raw = obj[key] as? JsonObject ?: return emptyMap()
            return raw.mapNotNull { (k, v) ->
                val textValue = v.jsonPrimitive.contentOrNull ?: return@mapNotNull null
                try { k to Base64.getDecoder().decode(textValue) } catch (_: Exception) { null }
            }.toMap()
        }
        fun strings(key: String): Map<String, String> {
            val raw = obj[key] as? JsonObject ?: return emptyMap()
            return raw.mapNotNull { (k, v) -> v.jsonPrimitive.contentOrNull?.let { k to it } }.toMap()
        }
        val share = FolderShare(
            format = format,
            createdAt = obj["createdAt"]?.jsonPrimitive?.contentOrNull ?: "",
            folderName = obj["folderName"]?.jsonPrimitive?.contentOrNull ?: folders.first().name,
            folders = folders,
            cards = cards,
            pictures = bytes("pictures"),
            pictureSHA = strings("pictureSHA"),
            pictureKinds = (obj["pictureKinds"] as? JsonObject)?.mapValues { FolderPictureKind.decode(it.value.jsonPrimitive.contentOrNull) }.orEmpty(),
            recordings = bytes("recordings"),
            recordingSHA = strings("recordingSHA"),
            labels = strings("labels"),
        )
        validate(share)
        return share
    }

    fun decode(bytes: ByteArray): FolderShare = decode(bytes.toString(Charsets.UTF_8))

    /**
     * Add this folder to a board without replacing it. Folder ids are remapped
     * so a second import is a second copy, and existing ids are not overwritten.
     */
    fun applyAdditive(share: FolderShare, existingSlugs: Set<String> = emptySet()): AppliedFolderShare {
        validate(share)
        val idMap = linkedMapOf<String, String>()
        share.folders.forEach { folder ->
            idMap[folder.id] = uniqueId("share-${BoardOverlays.slugify(folder.name)}", existingSlugs + idMap.values)
        }
        val slugMap = linkedMapOf<String, String>()
        share.cards.forEach { card ->
            val base = if (card.slug in existingSlugs || card.slug in slugMap.values) "share-${card.slug}" else card.slug
            slugMap[card.slug] = uniqueId(base, existingSlugs + slugMap.values + idMap.values)
        }
        val addedFolders = share.folders.map { folder ->
            AddedFolder(
                slug = idMap.getValue(folder.id),
                name = share.labels[folder.id] ?: folder.name,
                parentId = folder.parentId?.let { idMap[it] },
                imageUrl = folder.imageURL,
            )
        }
        val addedWords = share.cards.map { card ->
            val newSlug = slugMap.getValue(card.slug)
            val parent = share.folders.firstOrNull { it.memberSlugs.contains(card.slug) }
            AddedWord(
                slug = newSlug,
                word = share.labels[card.slug] ?: card.word,
                folderId = parent?.id?.let { idMap[it] },
                imageUrl = card.imageURL,
                audioUrl = card.audioURL,
            )
        }
        val pictures = mutableMapOf<String, ByteArray>()
        for ((key, sha) in share.pictureSHA) {
            val data = share.pictures[sha] ?: continue
            val newKey = idMap[key] ?: slugMap[key] ?: key
            pictures[newKey] = data
        }
        return AppliedFolderShare(
            share = share,
            idMap = idMap,
            addedFolders = addedFolders,
            addedWords = addedWords,
            pictures = pictures,
        )
    }

    fun make(
        folderName: String,
        folders: List<ShareFolder>,
        cards: List<ShareCard>,
        images: Map<String, ByteArray> = emptyMap(),
        kinds: Map<String, FolderPictureKind> = emptyMap(),
        labels: Map<String, String> = emptyMap(),
        includeFamilyPhotos: Boolean = true,
        includeAppPictures: Boolean = true,
    ): FolderShare {
        if (folders.isEmpty()) throw FolderShareException.FolderNotFound
        val pictures = mutableMapOf<String, ByteArray>()
        val pictureSHA = mutableMapOf<String, String>()
        val pictureKinds = mutableMapOf<String, FolderPictureKind>()
        val keys = (images.keys + folders.map { it.id } + cards.map { it.slug }).toSet()
        for (key in keys.sorted()) {
            val data = images[key] ?: continue
            if (data.isEmpty()) continue
            val kind = kinds[key] ?: FolderPictureKind.APP
            pictureKinds[key] = kind
            val include = if (kind == FolderPictureKind.FAMILY) includeFamilyPhotos else includeAppPictures
            if (!include) continue
            val sha = sha256(data)
            pictures[sha] = data
            pictureSHA[key] = sha
        }
        return FolderShare(
            folderName = folderName,
            folders = folders,
            cards = cards,
            pictures = pictures,
            pictureSHA = pictureSHA,
            pictureKinds = pictureKinds,
            labels = labels,
        )
    }

    private fun uniqueId(base: String, taken: Set<String>): String {
        var candidate = base
        var n = 2
        while (candidate in taken) {
            candidate = "$base-$n"
            n += 1
        }
        return candidate
    }
}
