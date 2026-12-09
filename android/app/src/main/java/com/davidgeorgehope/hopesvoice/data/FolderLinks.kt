package com.davidgeorgehope.hopesvoice.data

/** A folder that a new folder button can open instead of making a new one (#174). */
data class FolderLinkChoice(val id: String, val name: String)

/**
 * Button editor folder link, as in the iOS editor's "Opens folder" picker: the first choice makes a
 * new folder named like the label, then every folder on the board once, by name ignoring case.
 * Shared cases: tests/shared/cases/editor-folder-link.json.
 */
object FolderLinks {
    const val HEADING = "Opens folder"
    const val NEW_FOLDER = "New folder named like the label"

    /** Real folders only: link buttons (not canonical) and deleted folders are left out. */
    fun choices(
        folders: Collection<SearchableFolder>,
        removed: Set<String> = emptySet(),
        label: (String, String) -> String = { _, name -> name },
    ): List<FolderLinkChoice> =
        folders.asSequence()
            .filter { it.canonical && it.id !in removed && "folder:${it.id}" !in removed }
            .distinctBy { it.id }
            .map { FolderLinkChoice(it.id, label(it.id, it.name)) }
            .sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name })
            .toList()

    /** The folder a new button opens: [linkId] when it is one of [choices], else null (make a new folder). */
    fun target(linkId: String?, choices: List<FolderLinkChoice>): String? =
        linkId?.takeIf { id -> choices.any { it.id == id } }
}
