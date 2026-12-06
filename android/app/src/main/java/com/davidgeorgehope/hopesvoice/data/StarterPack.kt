package com.davidgeorgehope.hopesvoice.data

import java.io.InputStream

/**
 * The 36 starter words and pictures shipped inside the app (assets/starter, a byte copy of the iOS StarterPack), so a
 * brand-new install shows a full board with pictures on first launch even with no internet. The server's starter
 * board uses the same slugs, so the first online refresh just confirms it. Same rules as iOS seedStarterPackIfNew.
 */
object StarterPack {
    const val DIR = "starter"
    const val BOARD_FILE = "starter-board.json"

    /**
     * Seeds [store] with the starter board and its pictures on a brand-new install only: never on an install that had a
     * board before (legacy seed), already has a saved board, or has an imported board. [open] reads a file of the pack.
     * Returns true when it seeded.
     */
    fun seedIfNew(
        identity: InstallIdentity,
        store: AssetStore,
        imported: ImportedBoardStore,
        open: (String) -> InputStream?,
    ): Boolean {
        if (identity.seed != InstallIdentity.Seed.STARTER) return false
        if (imported.read() != null || store.loadBoard(null) != null) return false
        val board = try {
            open(BOARD_FILE)?.use { BoardJson.decodeBoard(it.readBytes().decodeToString()) }
        } catch (_: Exception) {
            null
        } ?: return false
        val ready = board.items.filter { item ->
            if (item.kind != BoardItemKind.WORD) return@filter false
            if (store.hasImage(item.slug)) return@filter true
            val bytes = try { open("${item.slug}.png")?.use { it.readBytes() } } catch (_: Exception) { null }
            bytes != null && store.writeImage(item.slug, bytes)
        }
        if (ready.isEmpty()) return false
        store.saveBoard(board.copy(items = ready, count = ready.size))
        return true
    }
}
