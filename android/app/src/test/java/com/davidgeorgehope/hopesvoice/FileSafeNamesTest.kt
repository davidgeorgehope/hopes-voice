package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.ImportedBoard
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Picture file names for cell ids with ':' (#178): tests/shared/cases/file-safe-names.json, the data iOS BoardImportTests checks. */
class FileSafeNamesTest {
    private val shared = Json.parseToJsonElement(File("../../tests/shared/cases/file-safe-names.json").readText()).jsonObject

    @Test
    fun namesCases() {
        val cases = shared["names"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 5)
        for (c in cases) assertEquals(c["id"]!!.jsonPrimitive.content, c["expect"]!!.jsonPrimitive.content, ImportedBoard.fileSafeName(c["id"]!!.jsonPrimitive.content))
    }

    @Test
    fun resolveCases() {
        val cases = shared["resolve"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 7)
        for (c in cases) {
            val dir = Files.createTempDirectory("board").toFile()
            for (f in c["files"]!!.jsonArray) File(dir, f.jsonPrimitive.content).also { it.parentFile.mkdirs() }.writeBytes(byteArrayOf(1))
            val found = ImportedBoard.resolveGeneratedImage(c["cell"]!!.jsonPrimitive.content, dir, emptyList())
            val expect = c["expect"]!!
            val id = c["id"]!!.jsonPrimitive.content
            if (expect is JsonNull) assertEquals(id, null, found)
            else assertEquals(id, expect.jsonPrimitive.content, found?.relativeTo(dir)?.path)
        }
    }
}
