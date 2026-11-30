package com.davidgeorgehope.hopesvoice.caregiver

import java.io.File

/**
 * Slice 1 stored one board cache at `hopesvoice-cache/`. Profiles now keep
 * each child's cache under `hopesvoice/profiles/<id>/`. Move the old files
 * into Child 1 once, and leave them there if Child 1 already has a board.
 */
object LegacyCacheMigration {
    fun migrate(legacyCache: File, profiles: ProfileStore) {
        if (!legacyCache.isDirectory) return
        val dest = profiles.directoryFor(KidProfile.CHILD1)
        if (File(dest, "boards.json").isFile) return
        val hasContent = legacyCache.walkTopDown().any { it.isFile }
        if (!hasContent) return
        dest.mkdirs()
        legacyCache.walkTopDown().forEach { source ->
            if (source == legacyCache) return@forEach
            val target = File(dest, source.relativeTo(legacyCache).path)
            if (source.isDirectory) {
                target.mkdirs()
            } else if (!target.exists()) {
                target.parentFile?.mkdirs()
                source.copyTo(target, overwrite = false)
            }
        }
    }
}
