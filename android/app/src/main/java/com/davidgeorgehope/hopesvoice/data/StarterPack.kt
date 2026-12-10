package com.davidgeorgehope.hopesvoice.data

import java.io.InputStream

/**
 * The 36 starter words, pictures and voice clips shipped inside the app (assets/starter, a byte copy of the iOS
 * StarterPack), so a brand-new install shows a full, talking board on first launch even with no internet. The server's
 * starter board uses the same slugs, so the first online refresh just confirms it. Same rules as iOS seedStarterPackIfNew.
 */
object StarterPack {
    const val DIR = "starter"
    const val BOARD_FILE = "starter-board.json"

    /**
     * Seeds [store] with the starter board, its pictures and voice clips on a brand-new install only: never on an
     * install that had a board before (legacy seed), already has a saved board, or has an imported board. [open] reads
     * a file of the pack. Returns true when it seeded.
     */
    fun seedIfNew(
        identity: InstallIdentity,
        store: AssetStore,
        imported: ImportedBoardStore,
        open: (String) -> InputStream?,
    ): Boolean {
        if (identity.seed != InstallIdentity.Seed.STARTER) return false
        if (imported.read() != null || store.loadBoard(null) != null) return false
        val board = board(open) ?: return false
        val ready = board.items.filter { item ->
            if (item.kind != BoardItemKind.WORD) return@filter false
            if (store.hasImage(item.slug)) return@filter true
            val bytes = read(open, "${item.slug}.png")
            bytes != null && store.writeImage(item.slug, bytes)
        }
        if (ready.isEmpty()) return false
        installVoices(store, open, board)
        store.saveBoard(board.copy(items = ready, count = ready.size))
        return true
    }

    /**
     * Copies each starter word's bundled voice clip into [store] where the word has none yet (#172), so an install that
     * was seeded before the clips shipped, or whose board came from the server offline, plays them too. Never replaces
     * a clip that is already there. Returns the slugs that have a clip afterwards.
     */
    fun installVoices(store: AssetStore, open: (String) -> InputStream?, board: BoardResponse? = board(open)): List<String> {
        val words = board?.items?.filter { it.kind == BoardItemKind.WORD }.orEmpty()
        return words.filter { item ->
            if (store.hasAudio(item.slug)) return@filter true
            val bytes = read(open, "${item.slug}.mp3")
            bytes != null && store.writeAudio(item.slug, bytes)
        }.map { it.slug }
    }

    private fun board(open: (String) -> InputStream?): BoardResponse? = try {
        open(BOARD_FILE)?.use { BoardJson.decodeBoard(it.readBytes().decodeToString()) }
    } catch (_: Exception) {
        null
    }

    private fun read(open: (String) -> InputStream?, name: String): ByteArray? =
        try { open(name)?.use { it.readBytes() } } catch (_: Exception) { null }
}
