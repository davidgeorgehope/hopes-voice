package com.davidgeorgehope.hopesvoice.data

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import java.io.File

/** Import a whole board folder (board JSON plus images/ and generated/), as the iOS importer accepts a folder. */
object BoardFolderImport {
    /** The board file in a folder: a *.bestwishes.json first, else the only other .json. */
    fun pickBoardFile(names: List<String>): String? {
        val json = names.filter { it.endsWith(".json", ignoreCase = true) }.sorted()
        return json.firstOrNull { it.endsWith(".bestwishes.json", ignoreCase = true) } ?: json.singleOrNull()
    }

    /** Copy the picked folder tree (top level plus one level of subfolders) into [dest]; returns the board file. */
    fun copyTree(resolver: ContentResolver, tree: Uri, dest: File): File? {
        dest.deleteRecursively()
        dest.mkdirs()
        copyChildren(resolver, tree, DocumentsContract.getTreeDocumentId(tree), dest, depth = 0)
        val name = pickBoardFile(dest.listFiles()?.filter { it.isFile }?.map { it.name }.orEmpty()) ?: return null
        return File(dest, name)
    }

    private fun copyChildren(resolver: ContentResolver, tree: Uri, parentId: String, dest: File, depth: Int) {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        resolver.query(children, columns, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0)
                val name = File(c.getString(1) ?: continue).name
                if (name.startsWith(".")) continue
                if (c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (depth < 1) File(dest, name).also { it.mkdirs() }.let { copyChildren(resolver, tree, id, it, depth + 1) }
                } else {
                    resolver.openInputStream(DocumentsContract.buildDocumentUriUsingTree(tree, id))?.use { input ->
                        File(dest, name).outputStream().use { input.copyTo(it) }
                    }
                }
            }
        }
    }
}
