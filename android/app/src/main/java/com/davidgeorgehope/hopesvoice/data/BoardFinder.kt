package com.davidgeorgehope.hopesvoice.data

data class SearchHit(
    val id: String,
    val kind: Kind,
    val label: String,
    val pathNames: List<String>,
    val pathIds: List<String>,
    val isHidden: Boolean,
    val targetId: String,
    val spokenText: String,
) {
    enum class Kind { WORD, FOLDER, PHRASE }

    val pathText: String
        get() = if (pathNames.isEmpty()) "Home" else "Home › " + pathNames.joinToString(" › ")
}

sealed class SearchGuideStep {
    abstract val highlightId: String
    abstract val instruction: String

    data object Home : SearchGuideStep() {
        override val highlightId: String = "folderHome"
        override val instruction: String = "Tap Home"
    }

    data class OpenFolder(val id: String, val name: String) : SearchGuideStep() {
        override val highlightId: String = "folder:$id"
        override val instruction: String = "Tap $name"
    }

    data class TapWord(val slug: String, val word: String) : SearchGuideStep() {
        override val highlightId: String = slug
        override val instruction: String = "Tap $word"
    }
}

data class SearchGuide(
    val targetLabel: String,
    val steps: List<SearchGuideStep>,
    val index: Int = 0,
) {
    val next: SearchGuideStep? get() = steps.getOrNull(index)
    val isFinished: Boolean get() = index >= steps.size
    fun advanced(): SearchGuide = copy(index = index + 1)
}

data class SearchableFolder(
    val id: String,
    val name: String,
    val parentId: String?,
    val canonical: Boolean = true,
)

data class SearchableWord(
    val slug: String,
    val word: String,
    val folderId: String?,
)

object BoardFinder {
    const val RECENT_CAP = 20

    fun hits(
        query: String,
        words: List<SearchableWord>,
        folders: List<SearchableFolder>,
        phrases: List<String> = emptyList(),
        hidden: Set<String> = emptySet(),
        label: (String, String) -> String = { _, fallback -> fallback },
    ): List<SearchHit> {
        val needle = query.trim()
        if (needle.isEmpty()) return emptyList()
        val out = mutableListOf<SearchHit>()
        for (folder in folders) {
            val name = label(folder.id, folder.name)
            if (matches(needle, name, folder.name, folder.id)) {
                val (names, ids) = path(to = folder.parentId, folders, label)
                out += SearchHit(
                    id = "folder:${folder.id}",
                    kind = SearchHit.Kind.FOLDER,
                    label = name,
                    pathNames = names,
                    pathIds = ids,
                    isHidden = hidden.contains("folder:${folder.id}") || hidden.contains(folder.id),
                    targetId = folder.id,
                    spokenText = name,
                )
            }
        }
        for (word in words) {
            val shown = label(word.slug, word.word)
            val (names, ids) = path(to = word.folderId, folders, label)
            if (matches(needle, shown, word.word, word.slug)) {
                out += SearchHit(
                    id = word.slug,
                    kind = SearchHit.Kind.WORD,
                    label = shown,
                    pathNames = names,
                    pathIds = ids,
                    isHidden = hidden.contains(word.slug),
                    targetId = word.slug,
                    spokenText = shown,
                )
            }
        }
        for (phrase in phrases) {
            if (phrase.contains(needle, ignoreCase = true)) {
                out += SearchHit(
                    id = "phrase:$phrase",
                    kind = SearchHit.Kind.PHRASE,
                    label = phrase,
                    pathNames = emptyList(),
                    pathIds = emptyList(),
                    isHidden = false,
                    targetId = phrase,
                    spokenText = phrase,
                )
            }
        }
        return out.sortedWith(compareBy<SearchHit> { it.isHidden }.thenBy { it.label.lowercase() })
    }

    fun path(
        to: String?,
        folders: List<SearchableFolder>,
        label: (String, String) -> String = { _, fallback -> fallback },
    ): Pair<List<String>, List<String>> {
        if (to == null) return emptyList<String>() to emptyList()
        val names = ArrayList<String>()
        val ids = ArrayList<String>()
        var current: String? = to
        val seen = mutableSetOf<String>()
        while (current != null && seen.add(current)) {
            val matches = folders.filter { it.id == current }
            val folder = matches.firstOrNull { it.canonical } ?: matches.firstOrNull() ?: break
            names.add(0, label(folder.id, folder.name))
            ids.add(0, folder.id)
            current = folder.parentId
        }
        return names to ids
    }

    fun guideSteps(hit: SearchHit, currentPath: List<String>): List<SearchGuideStep> {
        val steps = mutableListOf<SearchGuideStep>()
        val targetFolders = hit.pathIds
        val shared = commonPrefix(currentPath, targetFolders)
        val alreadyThere = shared.size == currentPath.size && shared.size == targetFolders.size
        if (!alreadyThere && (currentPath != shared || currentPath.size > targetFolders.size)) {
            if (currentPath.isNotEmpty()) steps += SearchGuideStep.Home
            for (id in targetFolders) {
                val name = hit.pathIds.zip(hit.pathNames).firstOrNull { it.first == id }?.second ?: id
                steps += SearchGuideStep.OpenFolder(id, name)
            }
        } else {
            for (id in targetFolders.drop(shared.size)) {
                val name = hit.pathIds.zip(hit.pathNames).firstOrNull { it.first == id }?.second ?: id
                steps += SearchGuideStep.OpenFolder(id, name)
            }
        }
        when (hit.kind) {
            SearchHit.Kind.WORD -> steps += SearchGuideStep.TapWord(hit.targetId, hit.spokenText)
            SearchHit.Kind.FOLDER -> {
                val last = steps.lastOrNull()
                val already = last is SearchGuideStep.OpenFolder && last.id == hit.targetId
                if (!already) steps += SearchGuideStep.OpenFolder(hit.targetId, hit.label)
            }
            SearchHit.Kind.PHRASE -> Unit
        }
        return steps
    }

    fun recordRecent(query: String, existing: List<String>): List<String> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return existing
        return (listOf(trimmed) + existing.filterNot { it.equals(trimmed, ignoreCase = true) }).take(RECENT_CAP)
    }

    private fun matches(needle: String, vararg values: String): Boolean =
        values.any { it.contains(needle, ignoreCase = true) }

    private fun commonPrefix(a: List<String>, b: List<String>): List<String> {
        val out = ArrayList<String>()
        for (i in 0 until minOf(a.size, b.size)) {
            if (a[i] != b[i]) break
            out += a[i]
        }
        return out
    }
}
