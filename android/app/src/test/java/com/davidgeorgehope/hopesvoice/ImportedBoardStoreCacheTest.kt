package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.FileImportedBoardStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test
import java.io.File
import java.nio.file.Files

class ImportedBoardStoreCacheTest {
    private val sample: String =
        javaClass.classLoader!!.getResource("sample.board.json")!!.readText()

    private fun file(): File = Files.createTempDirectory("store").toFile().resolve("import.json")

    @Test
    fun repeatedReadsReuseTheDecodedDocument() {
        val f = file()
        f.writeText(sample)
        val store = FileImportedBoardStore(f)
        val first = store.read()
        assertNotNull(first)
        assertSame("a folder open reads the board twice; the file must not be decoded twice", first, store.read())
    }

    @Test
    fun aWriteIsSeenByTheNextRead() {
        val f = file()
        f.writeText(sample)
        val store = FileImportedBoardStore(f)
        val before = store.read()!!
        val renamed = before.copy(profile = before.profile.copy(displayName = "Changed"))
        store.write(renamed)
        assertEquals("Changed", store.read()!!.profile.displayName)
    }

    @Test
    fun aFileChangedBehindTheStoreIsReread() {
        val f = file()
        f.writeText(sample)
        val store = FileImportedBoardStore(f)
        val before = store.read()!!
        val changed = BoardImport.encode(before.copy(profile = before.profile.copy(displayName = "Edited elsewhere")))
        f.writeText(changed)
        f.setLastModified(f.lastModified() + 5_000)
        val after = store.read()!!
        assertNotSame(before, after)
        assertEquals("Edited elsewhere", after.profile.displayName)
    }

    @Test
    fun deleteAndMissingFileReadAsNothing() {
        val f = file()
        f.writeText(sample)
        val store = FileImportedBoardStore(f)
        assertNotNull(store.read())
        store.delete()
        assertNull(store.read())
    }
}
