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
import java.io.File

/**
 * Local, per-profile edits on top of the fetched (or cached, or fixture) board.
 * Refetching the live board keeps these edits; they are not written to the
 * shared server API in this slice (POST /v1/cards would generate a paid
 * picture; DELETE would change the family's shared board).
 */
data class BoardOverlays(
    val labels: Map<String, String> = emptyMap(),
    val speak: Map<String, String> = emptyMap(),
    val hidden: Set<String> = emptySet(),
    val deleted: Set<String> = emptySet(),
    val order: Map<String, List<String>> = emptyMap(),
    val followUps: Map<String, ButtonFollowUp> = emptyMap(),
    val addedWords: List<AddedWord> = emptyList(),
    val addedFolders: List<AddedFolder> = emptyList(),
    /**
     * Buttons shown dimmed and not tappable ("coming soon", #172): word slugs, and folders as "folder:<slug>", the
     * same ids as iOS, so sync carries them both ways.
     */
    val comingSoon: Set<String> = emptySet(),
    /**
     * Folder membership changed by multi-edit Move / Paste (#175), as deltas on top of the fetched boards.
     * Keys are folder ids, or "" for Home. Words added to a folder show there; words removed from a board
     * no longer show there. A word can be in several folders (a copy keeps the original membership).
     */
    val membershipAdded: Map<String, List<String>> = emptyMap(),
    val membershipRemoved: Map<String, List<String>> = emptyMap(),
    /** Folder buttons moved by multi-edit (#175): folder slug -> its new parent folder id, or "" for Home. */
    val folderParents: Map<String, String> = emptyMap(),
    /**
     * Buttons moved or pasted by multi-edit (#175), so they can be drawn on their new board after a
     * relaunch, before the board they came from has been opened: slug -> [word, imageUrl, audioUrl].
     */
    val membershipCards: Map<String, List<String>> = emptyMap(),
) {
    fun isRemoved(slug: String): Boolean = slug in hidden || slug in deleted

    fun labelFor(slug: String, fallback: String): String =
        labels[slug]?.trim()?.ifEmpty { null } ?: fallback

    fun spokenFor(slug: String, fallback: String): String =
        speak[slug]?.trim()?.ifEmpty { null } ?: labelFor(slug, fallback)

    fun followUp(slug: String): ButtonFollowUp = followUps[slug] ?: ButtonFollowUp()

    companion object {
        val EMPTY = BoardOverlays()

        fun orderKey(folderId: String?): String = folderId ?: ""

        fun slugify(raw: String): String {
            val trimmed = raw.trim().lowercase()
            val slug = trimmed.replace(Regex("[^a-z0-9]+"), "-").trim('-')
            return slug.ifEmpty { "item" }
        }
    }
}

data class AddedWord(
    val slug: String,
    val word: String,
    val folderId: String?,
    val imageUrl: String = "",
    val audioUrl: String = "",
) {
    fun asCard(): WordCard = WordCard(
        word = word,
        slug = slug,
        imageUrl = imageUrl,
        audioUrl = audioUrl,
    )

    fun asItem(): BoardItem.Word = BoardItem.Word(asCard())
}

data class AddedFolder(
    val slug: String,
    val name: String,
    val parentId: String?,
    val imageUrl: String? = "/system/folder.png",
    /** A folder button that opens a folder already on the board (#174). Null: this button is its own, new folder. */
    val targetId: String? = null,
) {
    fun asCard(): FolderCard = FolderCard(
        slug = slug,
        name = name,
        imageUrl = imageUrl,
        folderId = parentId,
        children = emptyList(),
        targetId = targetId,
    )

    fun asItem(): BoardItem.Folder = BoardItem.Folder(asCard())
}

object BoardOverlayApplier {
    fun apply(
        items: List<BoardItem>,
        folderId: String?,
        overlays: BoardOverlays,
        includeHidden: Boolean = false,
    ): List<BoardItem> {
        val presented = items.mapNotNull { present(it, overlays, includeHidden) }
        val extras = extrasFor(folderId, overlays, includeHidden, existing = presented.map { it.slug }.toSet())
        val combined = presented + extras
        val order = overlays.order[BoardOverlays.orderKey(folderId)].orEmpty()
        if (order.isEmpty()) return combined
        val bySlug = combined.associateBy { it.slug }
        val result = ArrayList<BoardItem>(combined.size)
        val seen = mutableSetOf<String>()
        for (slug in order) {
            val item = bySlug[slug] ?: continue
            if (seen.add(slug)) result.add(item)
        }
        for (item in combined) {
            if (seen.add(item.slug)) result.add(item)
        }
        return result
    }

    /**
     * Home keeps the core-word tiles in a fixed order (motor memory). Caregiver
     * order only applies to the folders and added buttons after that grid.
     * [coreSlugs] are the slugs of the core-word row, including real board
     * buttons that a core word reused.
     */
    fun applyHome(
        coreThenFolders: List<BoardItem>,
        overlays: BoardOverlays,
        coreSlugs: Set<String>,
        includeHidden: Boolean = false,
    ): List<BoardItem> {
        val presented = coreThenFolders.mapNotNull { present(it, overlays, includeHidden) }
        val core = presented.filter { it.slug in coreSlugs }
        val rest = presented.filterNot { it.slug in coreSlugs }
        val extras = extrasFor(null, overlays, includeHidden, existing = presented.map { it.slug }.toSet())
        val tail = apply(
            items = rest + extras,
            folderId = null,
            overlays = overlays.copy(addedWords = emptyList(), addedFolders = emptyList()),
            includeHidden = includeHidden,
        )
        return core + tail
    }

    fun present(item: BoardItem, overlays: BoardOverlays, includeHidden: Boolean): BoardItem? {
        if (item.slug in overlays.deleted) return null
        if (item.slug in overlays.hidden && !includeHidden) return null
        return when (item) {
            is BoardItem.Word -> item.copy(
                card = item.card.copy(word = overlays.labelFor(item.slug, item.card.word)),
            )
            is BoardItem.Folder -> item.copy(
                folder = item.folder.copy(name = overlays.labelFor(item.slug, item.folder.name)),
            )
        }
    }

    private fun extrasFor(
        folderId: String?,
        overlays: BoardOverlays,
        includeHidden: Boolean,
        existing: Set<String>,
    ): List<BoardItem> {
        val words = overlays.addedWords
            .filter { it.folderId == folderId && it.slug !in existing }
            .map { it.asItem() }
        val folders = overlays.addedFolders
            .filter { it.parentId == folderId && it.slug !in existing }
            .map { it.asItem() }
        return (folders + words).mapNotNull { present(it, overlays, includeHidden) }
    }
}

interface BoardOverlayStore {
    fun read(): BoardOverlays
    fun write(value: BoardOverlays)
}

class MemoryBoardOverlayStore(
    initial: BoardOverlays = BoardOverlays.EMPTY,
) : BoardOverlayStore {
    private var value: BoardOverlays = initial
    override fun read(): BoardOverlays = value
    override fun write(value: BoardOverlays) { this.value = value }
}

class FileBoardOverlayStore(private val file: File) : BoardOverlayStore {
    override fun read(): BoardOverlays {
        if (!file.isFile) return BoardOverlays.EMPTY
        return decode(file.readText())
    }

    override fun write(value: BoardOverlays) {
        file.parentFile?.mkdirs()
        file.writeText(encode(value))
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun encode(value: BoardOverlays): String {
            fun mapStrings(map: Map<String, String>) = JsonObject(map.mapValues { JsonPrimitive(it.value) })
            fun stringList(list: List<String>) = JsonArray(list.map { JsonPrimitive(it) })
            val order = JsonObject(value.order.mapValues { stringList(it.value) })
            val follow = JsonObject(
                value.followUps.mapValues { (_, followUp) ->
                    JsonObject(
                        buildMap {
                            followUp.after?.let { put("after", JsonPrimitive(it.encode())) }
                            followUp.onHold?.let { put("onHold", JsonPrimitive(it.encode())) }
                        },
                    )
                },
            )
            val addedWords = JsonArray(
                value.addedWords.map { word ->
                    JsonObject(
                        mapOf(
                            "slug" to JsonPrimitive(word.slug),
                            "word" to JsonPrimitive(word.word),
                            "folder_id" to (word.folderId?.let { JsonPrimitive(it) } ?: JsonNull),
                            "image_url" to JsonPrimitive(word.imageUrl),
                            "audio_url" to JsonPrimitive(word.audioUrl),
                        ),
                    )
                },
            )
            val addedFolders = JsonArray(
                value.addedFolders.map { folder ->
                    JsonObject(
                        mapOf(
                            "slug" to JsonPrimitive(folder.slug),
                            "name" to JsonPrimitive(folder.name),
                            "parent_id" to (folder.parentId?.let { JsonPrimitive(it) } ?: JsonNull),
                            "image_url" to (folder.imageUrl?.let { JsonPrimitive(it) } ?: JsonNull),
                            "target_id" to (folder.targetId?.let { JsonPrimitive(it) } ?: JsonNull),
                        ),
                    )
                },
            )
            return JsonObject(
                mapOf(
                    "labels" to mapStrings(value.labels),
                    "speak" to mapStrings(value.speak),
                    "hidden" to stringList(value.hidden.sorted()),
                    "deleted" to stringList(value.deleted.sorted()),
                    "order" to order,
                    "followUps" to follow,
                    "addedWords" to addedWords,
                    "addedFolders" to addedFolders,
                    "comingSoon" to stringList(value.comingSoon.sorted()),
                    "membershipAdded" to JsonObject(value.membershipAdded.mapValues { stringList(it.value) }),
                    "membershipRemoved" to JsonObject(value.membershipRemoved.mapValues { stringList(it.value) }),
                    "folderParents" to mapStrings(value.folderParents),
                    "membershipCards" to JsonObject(value.membershipCards.mapValues { stringList(it.value) }),
                ),
            ).toString()
        }

        fun decode(text: String): BoardOverlays {
            val obj = try {
                json.parseToJsonElement(text).jsonObject
            } catch (_: Exception) {
                return BoardOverlays.EMPTY
            }
            fun stringMap(key: String): Map<String, String> {
                val raw = obj[key] as? JsonObject ?: return emptyMap()
                return raw.mapNotNull { (k, v) -> v.jsonPrimitive.contentOrNull?.let { k to it } }.toMap()
            }
            fun stringSet(key: String): Set<String> {
                val raw = obj[key]?.jsonArray ?: return emptySet()
                return raw.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.toSet()
            }
            fun stringLists(key: String): Map<String, List<String>> {
                val raw = obj[key] as? JsonObject ?: return emptyMap()
                return raw.mapValues { (_, v) -> (v as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty() }
            }
            val order = (obj["order"] as? JsonObject)?.mapValues { (_, v) ->
                v.jsonArray.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
            } ?: emptyMap()
            val follow = (obj["followUps"] as? JsonObject)?.mapNotNull { (slug, v) ->
                val fo = v as? JsonObject ?: return@mapNotNull null
                val after = AfterWord.decode(fo["after"]?.jsonPrimitive?.contentOrNull)
                val onHold = AfterWord.decode(fo["onHold"]?.jsonPrimitive?.contentOrNull)
                val followUp = ButtonFollowUp(after = after, onHold = onHold)
                if (followUp.isEmpty) null else slug to followUp
            }?.toMap() ?: emptyMap()
            val addedWords = obj["addedWords"]?.jsonArray?.mapNotNull { el ->
                val w = el as? JsonObject ?: return@mapNotNull null
                val slug = w["slug"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                val word = w["word"]?.jsonPrimitive?.contentOrNull ?: slug
                AddedWord(
                    slug = slug,
                    word = word,
                    folderId = w["folder_id"]?.jsonPrimitive?.contentOrNull,
                    imageUrl = w["image_url"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                    audioUrl = w["audio_url"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                )
            }.orEmpty()
            val addedFolders = obj["addedFolders"]?.jsonArray?.mapNotNull { el ->
                val f = el as? JsonObject ?: return@mapNotNull null
                val slug = f["slug"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                AddedFolder(
                    slug = slug,
                    name = f["name"]?.jsonPrimitive?.contentOrNull ?: slug,
                    parentId = f["parent_id"]?.jsonPrimitive?.contentOrNull,
                    imageUrl = f["image_url"]?.jsonPrimitive?.contentOrNull,
                    targetId = f["target_id"]?.jsonPrimitive?.contentOrNull?.ifBlank { null },
                )
            }.orEmpty()
            return BoardOverlays(
                labels = stringMap("labels"),
                speak = stringMap("speak"),
                hidden = stringSet("hidden"),
                deleted = stringSet("deleted"),
                order = order,
                followUps = follow,
                addedWords = addedWords,
                addedFolders = addedFolders,
                comingSoon = stringSet("comingSoon"),
                membershipAdded = stringLists("membershipAdded"),
                membershipRemoved = stringLists("membershipRemoved"),
                folderParents = stringMap("folderParents"),
                membershipCards = stringLists("membershipCards"),
            )
        }
    }
}

/** Caregiver mutations against a [BoardOverlayStore]. All changes stay on this device. */
class BoardEditor(private val store: BoardOverlayStore) {
    fun current(): BoardOverlays = store.read()

    fun applyShare(applied: AppliedFolderShare): AppliedFolderShare {
        val overlays = store.read()
        val order = overlays.order.toMutableMap()
        for (folder in applied.addedFolders) {
            val key = BoardOverlays.orderKey(folder.parentId)
            order[key] = order[key].orEmpty() + folder.slug
        }
        for (word in applied.addedWords) {
            val key = BoardOverlays.orderKey(word.folderId)
            order[key] = order[key].orEmpty() + word.slug
        }
        store.write(
            overlays.copy(
                addedFolders = overlays.addedFolders + applied.addedFolders,
                addedWords = overlays.addedWords + applied.addedWords,
                order = order,
            ),
        )
        return applied
    }

    fun addWord(raw: String, folderId: String?): AddedWord? {
        val word = raw.trim()
        if (word.isEmpty()) return null
        val overlays = store.read()
        val slug = uniqueSlug(BoardOverlays.slugify(word), overlays, prefix = "local-")
        val added = AddedWord(slug = slug, word = word, folderId = folderId)
        val key = BoardOverlays.orderKey(folderId)
        val order = overlays.order[key].orEmpty() + slug
        store.write(
            overlays.copy(
                addedWords = overlays.addedWords + added,
                order = overlays.order + (key to order),
            ),
        )
        return added
    }

    fun addPostedCard(card: WordCard, folderId: String?): AddedWord? {
        val word = card.word.trim()
        if (word.isEmpty() || card.slug.isBlank()) return null
        val overlays = store.read()
        if (overlays.addedWords.any { it.slug == card.slug }) return overlays.addedWords.first { it.slug == card.slug }
        val added = AddedWord(
            slug = card.slug,
            word = word,
            folderId = folderId,
            imageUrl = card.imageUrl,
            audioUrl = card.audioUrl,
        )
        val key = BoardOverlays.orderKey(folderId)
        val order = overlays.order[key].orEmpty() + card.slug
        store.write(
            overlays.copy(
                addedWords = overlays.addedWords + added,
                order = overlays.order + (key to order),
            ),
        )
        return added
    }

    /** A new folder button in [parentId]. With [targetId] it opens that existing folder; without, it is a new, empty folder. */
    fun addFolder(raw: String, parentId: String?, targetId: String? = null): AddedFolder? {
        val name = raw.trim()
        if (name.isEmpty()) return null
        val overlays = store.read()
        val slug = uniqueSlug(BoardOverlays.slugify(name), overlays, prefix = "local-")
        val added = AddedFolder(slug = slug, name = name, parentId = parentId, targetId = targetId?.ifBlank { null })
        val key = BoardOverlays.orderKey(parentId)
        val order = overlays.order[key].orEmpty() + slug
        store.write(
            overlays.copy(
                addedFolders = overlays.addedFolders + added,
                order = overlays.order + (key to order),
            ),
        )
        return added
    }

    fun rename(slug: String, raw: String): Boolean {
        if (slug.isEmpty()) return false
        val trimmed = raw.trim()
        val overlays = store.read()
        val labels = overlays.labels.toMutableMap()
        if (trimmed.isEmpty()) labels.remove(slug) else labels[slug] = trimmed
        val addedWords = overlays.addedWords.map {
            if (it.slug == slug && trimmed.isNotEmpty()) it.copy(word = trimmed) else it
        }
        val addedFolders = overlays.addedFolders.map {
            if (it.slug == slug && trimmed.isNotEmpty()) it.copy(name = trimmed) else it
        }
        store.write(overlays.copy(labels = labels, addedWords = addedWords, addedFolders = addedFolders))
        return true
    }

    fun setSpokenText(slug: String, raw: String): Boolean {
        if (slug.isEmpty()) return false
        val trimmed = raw.trim()
        val overlays = store.read()
        val speak = overlays.speak.toMutableMap()
        if (trimmed.isEmpty()) speak.remove(slug) else speak[slug] = trimmed
        store.write(overlays.copy(speak = speak))
        return true
    }

    fun setFollowUp(slug: String, followUp: ButtonFollowUp): Boolean {
        if (slug.isEmpty()) return false
        val overlays = store.read()
        val followUps = overlays.followUps.toMutableMap()
        if (followUp.isEmpty) followUps.remove(slug) else followUps[slug] = followUp
        store.write(overlays.copy(followUps = followUps))
        return true
    }

    fun hide(slug: String): Boolean = setHidden(slug, hidden = true)

    fun unhide(slug: String): Boolean = setHidden(slug, hidden = false)

    private fun setHidden(slug: String, hidden: Boolean): Boolean {
        if (slug.isEmpty()) return false
        val overlays = store.read()
        val next = overlays.hidden.toMutableSet()
        if (hidden) next.add(slug) else next.remove(slug)
        store.write(overlays.copy(hidden = next))
        return true
    }

    fun delete(slug: String): Boolean {
        if (slug.isEmpty()) return false
        val overlays = store.read()
        val addedWord = overlays.addedWords.any { it.slug == slug }
        val addedFolder = overlays.addedFolders.any { it.slug == slug }
        val next = overlays.copy(
            addedWords = overlays.addedWords.filterNot { it.slug == slug },
            addedFolders = overlays.addedFolders.filterNot { it.slug == slug },
            labels = overlays.labels - slug,
            speak = overlays.speak - slug,
            hidden = overlays.hidden - slug,
            followUps = overlays.followUps - slug,
            deleted = if (addedWord || addedFolder) overlays.deleted else overlays.deleted + slug,
            order = overlays.order.mapValues { (_, ids) -> ids.filterNot { it == slug } },
        )
        store.write(next)
        return true
    }

    fun reorder(folderId: String?, ids: List<String>): Boolean {
        val overlays = store.read()
        store.write(overlays.copy(order = overlays.order + (BoardOverlays.orderKey(folderId) to ids)))
        return true
    }

    fun move(slug: String, folderId: String?, steps: Int, currentIds: List<String> = emptyList()): Boolean {
        if (steps == 0) return false
        val overlays = store.read()
        val key = BoardOverlays.orderKey(folderId)
        val ids = (overlays.order[key] ?: currentIds).toMutableList()
        val index = ids.indexOf(slug)
        if (index < 0) return false
        val dest = (index + steps).coerceIn(0, ids.size - 1)
        if (dest == index) return false
        ids.removeAt(index)
        ids.add(dest, slug)
        store.write(overlays.copy(order = overlays.order + (key to ids)))
        return true
    }

    private fun uniqueSlug(base: String, overlays: BoardOverlays, prefix: String): String {
        val taken = takenSlugs(overlays)
        var candidate = prefix + base
        var n = 2
        while (candidate in taken) {
            candidate = prefix + base + "-" + n
            n += 1
        }
        return candidate
    }

    private fun takenSlugs(overlays: BoardOverlays): Set<String> {
        val taken = mutableSetOf<String>()
        taken += overlays.labels.keys
        taken += overlays.speak.keys
        taken += overlays.hidden
        taken += overlays.deleted
        taken += overlays.followUps.keys
        taken += overlays.addedWords.map { it.slug }
        taken += overlays.addedFolders.map { it.slug }
        overlays.order.values.forEach { taken += it }
        return taken
    }
}
