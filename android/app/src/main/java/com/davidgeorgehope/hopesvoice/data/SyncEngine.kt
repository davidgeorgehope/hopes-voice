package com.davidgeorgehope.hopesvoice.data

import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.File
import java.security.MessageDigest

data class SyncRecord(
    val profileId: String,
    val version: Int,
    val updatedAt: String = "",
    val author: String = "",
    val note: String = "",
    val doc: SyncDoc? = null,
)

data class SyncState(
    val baseVersion: Int = 0,
    val base: SyncDoc = SyncDoc.EMPTY,
    val pending: SyncDoc? = null,
    val pendingVersion: Int? = null,
    val pendingLocalBase: SyncDoc? = null,
    val uploaded: Set<String> = emptySet(),
    val fingerprints: Map<String, Fingerprint> = emptyMap(),
    val lastSyncedAtMs: Long? = null,
) {
    data class Fingerprint(val size: Int, val sha: String)
}

data class SyncOutcome(
    val version: Int,
    val hasPendingUpdate: Boolean,
    val pushed: Boolean,
)

sealed class SyncError : Exception() {
    data class Offline(override val message: String = "offline") : SyncError()
    data class NotFound(override val message: String = "not found") : SyncError()
    data class Conflict(val currentVersion: Int) : SyncError()
    data class Unauthorized(override val message: String = "unauthorized") : SyncError()
    data class Failed(val status: Int, override val message: String) : SyncError()
}

interface SyncClient {
    fun fetch(profile: String, haveVersion: Int?): SyncRecord?
    fun push(profile: String, doc: SyncDoc, expectedVersion: Int, note: String): SyncRecord
    fun hasBlob(sha: String): Boolean
    fun putBlob(sha: String, data: ByteArray)
    fun getBlob(sha: String): ByteArray
}

interface SyncStore {
    fun loadState(): SyncState
    fun saveState(state: SyncState)
    fun snapshot(state: SyncState): Pair<SyncDoc, SyncState>
    fun writeBlob(sha: String, data: ByteArray)
    fun readBlob(sha: String): ByteArray?
    fun readImage(slug: String): ByteArray?
    fun writeImage(slug: String, data: ByteArray)
    fun readRecording(slug: String): ByteArray?
    fun writeRecording(slug: String, data: ByteArray)
    fun removeRecording(slug: String)
    fun applyOverlays(overlays: SyncDoc.Overlays)
    fun applyBoard(doc: SyncDoc)
    fun applyHistory(history: List<MessageHistoryItem>?)
    fun comingSoon(): List<String> = emptyList()
    fun overlayStyles(): Map<String, CellStyle> = emptyMap()
    fun overlayPositions(): Map<String, Map<String, GridCoord>> = emptyMap()
}

object SyncHash {
    fun sha256(data: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(data)
        return digest.joinToString("") { byte -> "%02x".format(byte) }
    }
}

/**
 * In-memory stand-in for `/v1/sync`. Enough to prove ETags, If-Match, blobs, and offline.
 * Unit tests never point this at production.
 */
class MemorySyncServer : SyncClient {
    private val versions = mutableMapOf<String, MutableList<SyncRecord>>()
    private val blobs = mutableMapOf<String, ByteArray>()
    val counts = mutableMapOf<String, Int>()
    var reachable: Boolean = true
    var requireToken: String? = "test-token"
    var token: String? = "test-token"

    fun reset() {
        versions.clear(); blobs.clear(); counts.clear(); reachable = true
        requireToken = "test-token"; token = "test-token"
    }

    fun head(id: String): SyncRecord? = versions[id]?.lastOrNull()
    fun count(key: String): Int = counts[key] ?: 0

    private fun tick(key: String) {
        counts[key] = (counts[key] ?: 0) + 1
    }

    private fun ensureReachable() {
        if (!reachable) throw SyncError.Offline()
        if (requireToken != null && token != requireToken) throw SyncError.Unauthorized()
    }

    override fun fetch(profile: String, haveVersion: Int?): SyncRecord? {
        ensureReachable()
        tick("GET /v1/sync/profiles/$profile")
        val head = versions[profile]?.lastOrNull() ?: throw SyncError.NotFound()
        if (haveVersion != null && haveVersion == head.version) return null
        return head
    }

    override fun push(profile: String, doc: SyncDoc, expectedVersion: Int, note: String): SyncRecord {
        ensureReachable()
        tick("PUT /v1/sync/profiles/$profile")
        val current = versions[profile]?.lastOrNull()?.version ?: 0
        if (expectedVersion != current) throw SyncError.Conflict(current)
        val head = versions[profile]?.lastOrNull()
        if (head?.doc == doc) return head
        val record = SyncRecord(
            profileId = profile,
            version = current + 1,
            updatedAt = "now",
            author = "test",
            note = note,
            doc = doc,
        )
        versions.getOrPut(profile) { mutableListOf() }.add(record)
        return record
    }

    override fun hasBlob(sha: String): Boolean {
        ensureReachable()
        tick("blob")
        return blobs.containsKey(sha)
    }

    override fun putBlob(sha: String, data: ByteArray) {
        ensureReachable()
        tick("blob")
        blobs[sha] = data
    }

    override fun getBlob(sha: String): ByteArray {
        ensureReachable()
        tick("blob")
        return blobs[sha] ?: throw SyncError.NotFound()
    }
}

/** In-memory device store for tests. */
class MemorySyncStore : SyncStore {
    var state: SyncState = SyncState()
    var overlays: BoardOverlays = BoardOverlays.EMPTY
    var images: MutableMap<String, ByteArray> = mutableMapOf()
    var recordings: MutableMap<String, ByteArray> = mutableMapOf()
    var blobs: MutableMap<String, ByteArray> = mutableMapOf()
    var imported: BoardImportDocument? = null
    var history: List<MessageHistoryItem> = emptyList()
    var syncsHistory: Boolean = false
    var extrasPositions: Map<String, Map<String, GridCoord>> = emptyMap()
    var extrasStyles: Map<String, CellStyle> = emptyMap()

    override fun loadState(): SyncState = state
    override fun saveState(state: SyncState) {
        this.state = state
    }

    override fun snapshot(state: SyncState): Pair<SyncDoc, SyncState> {
        var next = state
        val imageHashes = mutableMapOf<String, String>()
        for ((slug, bytes) in images) {
            val sha = SyncHash.sha256(bytes)
            imageHashes[slug] = sha
            next = next.copy(fingerprints = next.fingerprints + (slug to SyncState.Fingerprint(bytes.size, sha)))
        }
        val recordingHashes = mutableMapOf<String, String>()
        for ((slug, bytes) in recordings) {
            val sha = SyncHash.sha256(bytes)
            recordingHashes[slug] = sha
            next = next.copy(fingerprints = next.fingerprints + ("voice:$slug" to SyncState.Fingerprint(bytes.size, sha)))
        }
        val board = imported?.let { JsonValue.from(kotlinx.serialization.json.Json.parseToJsonElement(BoardImport.encode(it))) }
        val doc = SyncDoc(
            board = board,
            overlays = SyncDoc.Overlays(
                hidden = overlays.hidden.sorted(),
                comingSoon = overlays.comingSoon.sorted(),
                order = overlays.order,
                labels = overlays.labels,
                positions = extrasPositions,
                speak = overlays.speak,
                styles = extrasStyles,
                followUps = overlays.followUps,
                recordings = recordingHashes,
            ),
            images = imageHashes,
            history = if (syncsHistory) history else null,
        )
        return doc to next
    }

    override fun writeBlob(sha: String, data: ByteArray) {
        blobs[sha] = data
    }

    override fun readBlob(sha: String): ByteArray? = blobs[sha]

    override fun readImage(slug: String): ByteArray? = images[slug]
    override fun writeImage(slug: String, data: ByteArray) {
        images[slug] = data
    }

    override fun readRecording(slug: String): ByteArray? = recordings[slug]
    override fun writeRecording(slug: String, data: ByteArray) {
        recordings[slug] = data
    }
    override fun removeRecording(slug: String) {
        recordings.remove(slug)
    }

    override fun applyOverlays(value: SyncDoc.Overlays) {
        overlays = overlays.copy(
            hidden = value.hidden.toSet(),
            order = value.order,
            labels = value.labels,
            speak = value.speak,
            followUps = value.followUps,
            comingSoon = value.comingSoon.toSet(),
        )
        extrasPositions = value.positions
        extrasStyles = value.styles
    }

    override fun applyBoard(doc: SyncDoc) {
        val raw = doc.board?.toElement()?.toString() ?: return
        imported = try {
            BoardImport.decode(raw)
        } catch (_: Exception) {
            imported
        }
    }

    override fun applyHistory(history: List<MessageHistoryItem>?) {
        if (history != null) this.history = history
    }

    override fun comingSoon(): List<String> = overlays.comingSoon.sorted()
    override fun overlayStyles(): Map<String, CellStyle> = extrasStyles
    override fun overlayPositions(): Map<String, Map<String, GridCoord>> = extrasPositions
}

object SyncPlanner {
    fun applyPlan(store: SyncStore): Pair<SyncDoc, SyncState>? {
        var state = store.loadState()
        val pending = state.pending ?: return null
        val localBase = state.pendingLocalBase ?: return null
        val (onDisk, snapped) = store.snapshot(state)
        state = snapped
        val final = SyncDoc.merge(base = localBase, local = onDisk, remote = pending)
        for ((slug, sha) in final.images) {
            if (onDisk.images[slug] == sha) continue
            val data = store.readBlob(sha) ?: continue
            if (SyncHash.sha256(data) != sha) continue
            store.writeImage(slug, data)
        }
        for ((slug, sha) in final.overlays.recordings) {
            if (onDisk.overlays.recordings[slug] == sha) continue
            val data = store.readBlob(sha) ?: continue
            if (SyncHash.sha256(data) != sha) continue
            store.writeRecording(slug, data)
        }
        for (slug in onDisk.overlays.recordings.keys) {
            if (final.overlays.recordings[slug] == null) store.removeRecording(slug)
        }
        store.saveState(state)
        return final to state
    }

    fun writeAndCommit(store: SyncStore, final: SyncDoc) {
        store.applyOverlays(final.overlays)
        store.applyBoard(final)
        store.applyHistory(final.history)
        val state = store.loadState()
        store.saveState(
            state.copy(pending = null, pendingLocalBase = null, pendingVersion = null),
        )
    }
}

/** Network half of sync. One profile at a time; never touches the UI. */
class SyncWorker(
    private val store: SyncStore,
    private val deviceName: String = "Android",
) {
    fun storedVersion(): Int = store.loadState().baseVersion

    fun sync(profileId: String, client: SyncClient): SyncOutcome {
        repeat(4) {
            var state = store.loadState()
            val (onDisk, snapped) = store.snapshot(state)
            state = snapped
            val local = if (state.pending != null && state.pendingLocalBase != null) {
                SyncDoc.merge(base = state.pendingLocalBase!!, local = onDisk, remote = state.pending!!)
            } else {
                onDisk
            }

            var remoteVersion = state.baseVersion
            var remoteDoc = state.base
            var remoteIsNew = false
            try {
                val record = client.fetch(profileId, if (state.baseVersion > 0) state.baseVersion else null)
                if (record != null && record.doc != null) {
                    remoteVersion = record.version
                    remoteDoc = record.doc
                    remoteIsNew = record.version != state.baseVersion
                }
            } catch (_: SyncError.NotFound) {
                remoteVersion = 0
                remoteDoc = SyncDoc.EMPTY
            }

            val merged = if (remoteIsNew) SyncDoc.merge(base = state.base, local = local, remote = remoteDoc) else local
            var pushed = false
            if (merged != remoteDoc) {
                uploadPictures(merged, local, state, client)
                uploadRecordings(merged, local, state, client)
                try {
                    val record = client.push(profileId, merged, remoteVersion, "edit on $deviceName")
                    state = state.copy(base = merged, baseVersion = record.version)
                    pushed = true
                } catch (_: SyncError.Conflict) {
                    store.saveState(state)
                    return@repeat
                }
            } else {
                state = state.copy(base = remoteDoc, baseVersion = remoteVersion)
            }

            if (merged != onDisk) {
                downloadPictures(merged, onDisk, client, store)
                downloadRecordings(merged, onDisk, client, store)
                state = state.copy(
                    pending = merged,
                    pendingVersion = state.baseVersion,
                    pendingLocalBase = onDisk,
                )
            }
            state = state.copy(lastSyncedAtMs = System.currentTimeMillis())
            store.saveState(state)
            return SyncOutcome(version = state.baseVersion, hasPendingUpdate = state.pending != null, pushed = pushed)
        }
        val state = store.loadState()
        return SyncOutcome(version = state.baseVersion, hasPendingUpdate = state.pending != null, pushed = false)
    }

    private fun uploadPictures(doc: SyncDoc, local: SyncDoc, state: SyncState, client: SyncClient) {
        val uploaded = state.uploaded.toMutableSet()
        for ((slug, sha) in doc.images) {
            if (local.images[slug] != sha || sha in uploaded) continue
            if (client.hasBlob(sha)) {
                uploaded += sha
                continue
            }
            val data = store.readImage(slug) ?: continue
            if (SyncHash.sha256(data) != sha) continue
            client.putBlob(sha, data)
            uploaded += sha
        }
        store.saveState(store.loadState().copy(uploaded = uploaded))
    }

    private fun uploadRecordings(doc: SyncDoc, local: SyncDoc, state: SyncState, client: SyncClient) {
        val uploaded = store.loadState().uploaded.toMutableSet()
        for ((slug, sha) in doc.overlays.recordings) {
            if (local.overlays.recordings[slug] != sha || sha in uploaded) continue
            if (client.hasBlob(sha)) {
                uploaded += sha
                continue
            }
            val data = store.readRecording(slug) ?: continue
            if (SyncHash.sha256(data) != sha) continue
            client.putBlob(sha, data)
            uploaded += sha
        }
        store.saveState(store.loadState().copy(uploaded = uploaded))
    }

    private fun downloadPictures(doc: SyncDoc, local: SyncDoc, client: SyncClient, store: SyncStore) {
        for ((slug, sha) in doc.images) {
            if (local.images[slug] == sha) continue
            val existing = store.readBlob(sha)
            if (existing != null && SyncHash.sha256(existing) == sha) continue
            val data = try {
                client.getBlob(sha)
            } catch (_: SyncError) {
                continue
            }
            if (SyncHash.sha256(data) != sha) continue
            store.writeBlob(sha, data)
        }
    }

    private fun downloadRecordings(doc: SyncDoc, local: SyncDoc, client: SyncClient, store: SyncStore) {
        for ((slug, sha) in doc.overlays.recordings) {
            if (local.overlays.recordings[slug] == sha) continue
            val existing = store.readBlob(sha)
            if (existing != null && SyncHash.sha256(existing) == sha) continue
            val data = try {
                client.getBlob(sha)
            } catch (_: SyncError) {
                continue
            }
            if (SyncHash.sha256(data) != sha) continue
            store.writeBlob(sha, data)
        }
    }
}

class FileSyncTokenStore(private val file: File) {
    fun read(): String? = if (file.isFile) file.readText().trim().ifEmpty { null } else null
    fun write(token: String?) {
        if (token.isNullOrBlank()) {
            file.delete()
        } else {
            file.parentFile?.mkdirs()
            file.writeText(token.trim())
        }
    }
}

data class SyncExtras(
    val comingSoon: List<String> = emptyList(),
    val positions: Map<String, Map<String, GridCoord>> = emptyMap(),
    val styles: Map<String, CellStyle> = emptyMap(),
)

enum class SyncStatus {
    OFF,
    IDLE,
    SYNCING,
    OFFLINE,
    UNAUTHORIZED,
    ERROR,
    ;

    fun text(version: Int = 0, message: String? = null): String = when (this) {
        OFF -> "Sync is off. Paste a token to turn it on."
        IDLE -> if (version > 0) "Synced · version $version" else "Ready to sync"
        SYNCING -> "Syncing…"
        OFFLINE -> "Offline · using the saved board"
        UNAUTHORIZED -> "The sync token was not accepted."
        ERROR -> message?.ifBlank { null } ?: "Sync could not finish."
    }
}

object SyncStateCodec {
    private val json = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }

    fun encode(state: SyncState): String {
        val fingerprints = kotlinx.serialization.json.JsonObject(
            state.fingerprints.mapValues { (_, fp) ->
                kotlinx.serialization.json.JsonObject(
                    mapOf(
                        "size" to kotlinx.serialization.json.JsonPrimitive(fp.size),
                        "sha" to kotlinx.serialization.json.JsonPrimitive(fp.sha),
                    ),
                )
            },
        )
        val contents = mutableMapOf<String, kotlinx.serialization.json.JsonElement>(
            "baseVersion" to kotlinx.serialization.json.JsonPrimitive(state.baseVersion),
            "base" to json.parseToJsonElement(SyncDoc.encode(state.base)),
            "uploaded" to kotlinx.serialization.json.JsonArray(state.uploaded.map { kotlinx.serialization.json.JsonPrimitive(it) }),
            "fingerprints" to fingerprints,
        )
        state.pending?.let { contents["pending"] = json.parseToJsonElement(SyncDoc.encode(it)) }
        state.pendingVersion?.let { contents["pendingVersion"] = kotlinx.serialization.json.JsonPrimitive(it) }
        state.pendingLocalBase?.let { contents["pendingLocalBase"] = json.parseToJsonElement(SyncDoc.encode(it)) }
        state.lastSyncedAtMs?.let { contents["lastSyncedAtMs"] = kotlinx.serialization.json.JsonPrimitive(it) }
        return kotlinx.serialization.json.JsonObject(contents).toString()
    }

    fun decode(text: String): SyncState {
        val obj = try {
            json.parseToJsonElement(text) as? kotlinx.serialization.json.JsonObject ?: return SyncState()
        } catch (_: Exception) {
            return SyncState()
        }
        fun doc(key: String): SyncDoc? = obj[key]?.let { el ->
            if (el is kotlinx.serialization.json.JsonNull) null else try { SyncDoc.decodeElement(el) } catch (_: Exception) { null }
        }
        val uploaded = (obj["uploaded"] as? kotlinx.serialization.json.JsonArray)
            ?.mapNotNull { (it as? kotlinx.serialization.json.JsonPrimitive)?.content }
            ?.toSet()
            .orEmpty()
        val fingerprints = (obj["fingerprints"] as? kotlinx.serialization.json.JsonObject)?.mapNotNull { (slug, raw) ->
            val o = raw as? kotlinx.serialization.json.JsonObject ?: return@mapNotNull null
            val sha = o["sha"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            val size = o["size"]?.jsonPrimitive?.intOrNull ?: 0
            slug to SyncState.Fingerprint(size = size, sha = sha)
        }?.toMap().orEmpty()
        return SyncState(
            baseVersion = obj["baseVersion"]?.jsonPrimitive?.intOrNull ?: 0,
            base = doc("base") ?: SyncDoc.EMPTY,
            pending = doc("pending"),
            pendingVersion = obj["pendingVersion"]?.jsonPrimitive?.intOrNull,
            pendingLocalBase = doc("pendingLocalBase"),
            uploaded = uploaded,
            fingerprints = fingerprints,
            lastSyncedAtMs = obj["lastSyncedAtMs"]?.jsonPrimitive?.longOrNull,
        )
    }
}

object SyncExtrasCodec {
    private val json = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }

    fun encode(value: SyncExtras): String = SyncDoc.encode(
        SyncDoc(overlays = SyncDoc.Overlays(comingSoon = value.comingSoon, positions = value.positions, styles = value.styles)),
    )

    fun decode(text: String): SyncExtras = try {
        val overlays = SyncDoc.decode(text).overlays
        SyncExtras(comingSoon = overlays.comingSoon, positions = overlays.positions, styles = overlays.styles)
    } catch (_: Exception) {
        SyncExtras()
    }
}

/** On-disk sync store for one profile. Token lives in a sibling app-private file, never here. */
class FileSyncStore(
    private val dir: File,
    private val overlays: BoardOverlayStore,
    private val imported: ImportedBoardStore,
    private val history: MessageHistoryStore,
    private val assets: AssetStore?,
    private val voices: VoiceStore,
    private val preferences: ProfilePreferencesStore,
    private val stateFile: File = File(dir, "sync-state.json"),
    private val extrasFile: File = File(dir, "sync-extras.json"),
    private val blobsDir: File = File(dir, "sync-blobs"),
) : SyncStore {
    private var extras: SyncExtras = if (extrasFile.isFile) SyncExtrasCodec.decode(extrasFile.readText()) else SyncExtras()

    init {
        // Button colors used to live only in sync extras; move them into the profile once, where the editor writes them.
        val marker = File(dir, "button-styles-in-preferences")
        if (!marker.exists()) {
            val prefs = preferences.read()
            if (extras.styles.isNotEmpty() && prefs.colors.styles.isEmpty()) {
                preferences.write(prefs.copy(colors = prefs.colors.copy(styles = extras.styles)))
            }
            dir.mkdirs()
            marker.writeText("1")
        }
        // Coming-soon buttons used to live only in sync extras; the starter presets (#172) edit them in the overlays.
        val comingSoonMarker = File(dir, "coming-soon-in-overlays")
        if (!comingSoonMarker.exists()) {
            val current = overlays.read()
            if (extras.comingSoon.isNotEmpty() && current.comingSoon.isEmpty()) {
                overlays.write(current.copy(comingSoon = extras.comingSoon.toSet()))
            }
            dir.mkdirs()
            comingSoonMarker.writeText("1")
        }
    }

    override fun loadState(): SyncState =
        if (stateFile.isFile) SyncStateCodec.decode(stateFile.readText()) else SyncState()

    override fun saveState(state: SyncState) {
        dir.mkdirs()
        val tmp = File(dir, "sync-state.json.tmp")
        tmp.writeText(SyncStateCodec.encode(state))
        if (stateFile.exists()) stateFile.delete()
        tmp.renameTo(stateFile)
    }

    override fun snapshot(state: SyncState): Pair<SyncDoc, SyncState> {
        var next = state
        val imageHashes = mutableMapOf<String, String>()
        val paths = assets?.imagePaths().orEmpty()
        for (slug in paths.keys) {
            val bytes = assets?.readImage(slug) ?: continue
            val sha = SyncHash.sha256(bytes)
            imageHashes[slug] = sha
            next = next.copy(fingerprints = next.fingerprints + (slug to SyncState.Fingerprint(bytes.size, sha)))
        }
        val recordingHashes = mutableMapOf<String, String>()
        for (slug in voices.slugs()) {
            val bytes = voices.read(slug) ?: continue
            val sha = SyncHash.sha256(bytes)
            recordingHashes[slug] = sha
            next = next.copy(fingerprints = next.fingerprints + ("voice:$slug" to SyncState.Fingerprint(bytes.size, sha)))
        }
        val board = imported.read()?.let { document ->
            JsonValue.from(kotlinx.serialization.json.Json.parseToJsonElement(BoardImport.encode(document)))
        }
        val current = overlays.read()
        val doc = SyncDoc(
            board = board,
            overlays = SyncDoc.Overlays(
                hidden = current.hidden.sorted(),
                comingSoon = current.comingSoon.sorted(),
                order = current.order,
                labels = current.labels,
                positions = extras.positions,
                speak = current.speak,
                styles = preferences.read().colors.styles,
                followUps = current.followUps,
                recordings = recordingHashes,
            ),
            images = imageHashes,
            history = if (preferences.read().syncsMessageHistory) history.read() else null,
        )
        return doc to next
    }

    override fun writeBlob(sha: String, data: ByteArray) {
        blobsDir.mkdirs()
        File(blobsDir, sha).writeBytes(data)
    }

    override fun readBlob(sha: String): ByteArray? {
        val file = File(blobsDir, sha)
        return if (file.isFile) file.readBytes() else null
    }

    override fun readImage(slug: String): ByteArray? = assets?.readImage(slug)
    override fun writeImage(slug: String, data: ByteArray) {
        assets?.writeImage(slug, data)
    }

    override fun readRecording(slug: String): ByteArray? = voices.read(slug)
    override fun writeRecording(slug: String, data: ByteArray) {
        voices.write(slug, data)
    }
    override fun removeRecording(slug: String) {
        voices.delete(slug)
    }

    override fun applyOverlays(value: SyncDoc.Overlays) {
        val current = overlays.read()
        overlays.write(
            current.copy(
                hidden = value.hidden.toSet(),
                order = value.order,
                labels = value.labels,
                speak = value.speak,
                followUps = value.followUps,
                comingSoon = value.comingSoon.toSet(),
            ),
        )
        extras = SyncExtras(comingSoon = value.comingSoon, positions = value.positions, styles = value.styles)
        extrasFile.parentFile?.mkdirs()
        extrasFile.writeText(SyncExtrasCodec.encode(extras))
        val prefs = preferences.read()
        if (value.styles.isNotEmpty() || prefs.colors.styles.isNotEmpty()) {
            preferences.write(prefs.copy(colors = prefs.colors.copy(styles = value.styles)))
        }
    }

    override fun applyBoard(doc: SyncDoc) {
        val raw = doc.board?.toElement()?.toString() ?: return
        try {
            imported.write(BoardImport.decodeAndValidate(raw))
        } catch (_: Exception) {
            // Keep the board already on disk if the payload is not a valid import.
        }
    }

    override fun applyHistory(history: List<MessageHistoryItem>?) {
        if (history != null) this.history.write(history)
    }

    override fun comingSoon(): List<String> = overlays.read().comingSoon.sorted()
    override fun overlayStyles(): Map<String, CellStyle> = extras.styles
    override fun overlayPositions(): Map<String, Map<String, GridCoord>> = extras.positions
}
