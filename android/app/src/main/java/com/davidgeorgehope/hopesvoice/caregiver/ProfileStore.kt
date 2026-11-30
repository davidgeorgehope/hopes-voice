package com.davidgeorgehope.hopesvoice.caregiver

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.util.UUID

/**
 * One child's setup on this device. The first two profiles keep the original
 * identities ("Child 1" / "Child 2") so saved keys stay stable.
 */
data class KidProfile(val id: String) {
    val fileKey: String get() = id

    val defaultName: String
        get() = when (id) {
            CHILD1_ID -> "Child 1"
            CHILD2_ID -> "Child 2"
            else -> id
        }

    companion object {
        const val CHILD1_ID = "child1"
        const val CHILD2_ID = "child2"
        val CHILD1 = KidProfile(CHILD1_ID)
        val CHILD2 = KidProfile(CHILD2_ID)
        val BUILTINS = listOf(CHILD1, CHILD2)
    }
}

enum class DeleteProfileError {
    LAST_PROFILE,
    UNKNOWN,
}

class ProfileStore(private val root: File) {
    private val catalogFile = File(root, "profiles.json")

    var profiles: List<KidProfile> = KidProfile.BUILTINS
        private set
    var active: KidProfile = KidProfile.CHILD1
        private set
    private var displayNames: MutableMap<String, String> = mutableMapOf()

    init {
        root.mkdirs()
        load()
    }

    fun displayName(profile: KidProfile): String {
        val custom = displayNames[profile.fileKey]?.trim().orEmpty()
        return custom.ifEmpty { profile.defaultName }
    }

    fun setDisplayName(name: String, profile: KidProfile) {
        val trimmed = name.trim()
        if (trimmed.isEmpty() || trimmed == profile.defaultName) {
            displayNames.remove(profile.fileKey)
        } else {
            displayNames[profile.fileKey] = trimmed
        }
        persist()
    }

    val activeName: String get() = displayName(active)

    fun directoryFor(profile: KidProfile): File =
        File(File(root, "profiles"), profile.fileKey).also { it.mkdirs() }

    fun addProfile(named: String? = null): KidProfile {
        val profile = KidProfile(id = "p-" + UUID.randomUUID().toString().lowercase())
        profiles = profiles + profile
        setDisplayName(named?.trim().orEmpty().ifEmpty { nextDefaultName() }, profile)
        persist()
        return profile
    }

    fun duplicate(source: KidProfile): KidProfile? {
        if (profiles.none { it.id == source.id }) return null
        val copy = addProfile(named = copyName(of = source))
        copyDirectory(directoryFor(source), directoryFor(copy))
        return copy
    }

    fun delete(profile: KidProfile): DeleteProfileError? {
        if (profiles.size <= 1) return DeleteProfileError.LAST_PROFILE
        val index = profiles.indexOfFirst { it.id == profile.id }
        if (index < 0) return DeleteProfileError.UNKNOWN
        deleteDirectory(directoryFor(profile))
        displayNames.remove(profile.fileKey)
        profiles = profiles.toMutableList().also { it.removeAt(index) }
        persist()
        if (active.id == profile.id) {
            profiles.firstOrNull()?.let { switchTo(it) }
        }
        return null
    }

    fun switchTo(profile: KidProfile): Boolean {
        val found = profiles.firstOrNull { it.id == profile.id } ?: return false
        active = found
        persist()
        return true
    }

    private fun nextDefaultName(): String {
        var number = 1
        val used = profiles.map { displayName(it) }.toSet()
        while (used.contains("Child $number")) number += 1
        return "Child $number"
    }

    private fun copyName(of: KidProfile): String = displayName(of) + " copy"

    private fun persist() {
        val names = JsonObject(displayNames.mapValues { JsonPrimitive(it.value) })
        val obj = JsonObject(
            mapOf(
                "active" to JsonPrimitive(active.id),
                "ids" to JsonArray(profiles.map { JsonPrimitive(it.id) }),
                "names" to names,
            ),
        )
        catalogFile.parentFile?.mkdirs()
        catalogFile.writeText(obj.toString())
    }

    private fun load() {
        if (!catalogFile.isFile) {
            persist()
            return
        }
        val rootObj = try {
            Json.parseToJsonElement(catalogFile.readText()).jsonObject
        } catch (_: Exception) {
            return
        }
        val ids = rootObj["ids"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }.orEmpty()
        val loaded = ids.map { KidProfile(it) }.ifEmpty { KidProfile.BUILTINS }
        profiles = loaded
        val namesObj = rootObj["names"] as? JsonObject
        displayNames = namesObj?.mapNotNull { (key, value) ->
            value.jsonPrimitive.contentOrNull?.let { key to it }
        }?.toMap()?.toMutableMap() ?: mutableMapOf()
        val activeId = rootObj["active"]?.jsonPrimitive?.contentOrNull
        active = profiles.firstOrNull { it.id == activeId } ?: profiles.first()
    }

    private fun copyDirectory(from: File, to: File) {
        if (!from.exists()) return
        to.mkdirs()
        from.walkTopDown().forEach { source ->
            val relative = source.relativeTo(from)
            val dest = File(to, relative.path)
            if (source.isDirectory) dest.mkdirs() else source.copyTo(dest, overwrite = true)
        }
    }

    private fun deleteDirectory(dir: File) {
        if (!dir.exists()) return
        dir.walkBottomUp().forEach { it.delete() }
    }
}
