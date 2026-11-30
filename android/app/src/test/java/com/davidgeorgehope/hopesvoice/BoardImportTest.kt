package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BOARD_IMPORT_FORMAT
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BoardImportException
import com.davidgeorgehope.hopesvoice.data.FileImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.ImportedBoard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

class BoardImportTest {
    private fun sample(): String =
        javaClass.classLoader!!.getResource("sample.board.json")!!.readText()

    @Test
    fun sampleFixtureIsValidAndLoadsExpectedBoards() {
        val document = BoardImport.decodeAndValidate(sample())
        assertEquals(BOARD_IMPORT_FORMAT, document.format)
        assertEquals("synthetic-test", document.source)
        assertEquals("Child 1", document.profile.displayName)
        assertEquals("home", document.profile.homeBoard)
        assertEquals(listOf("home", "food"), document.boards.map { it.id })
        assertEquals(4, document.boards[0].cells.size)
        assertEquals("water", document.boards[1].cells.single().id)
        assertTrue("transcriptNote stays in extra", document.extra.containsKey("transcriptNote"))
        assertTrue(BoardImport.validate(document).isValid)
    }

    @Test
    fun unknownFieldsArePreservedInExtra() {
        val document = BoardImport.decode(sample())
        assertEquals("public sample — no family data", document.extra["transcriptNote"]?.toString()?.trim('"'))
        val again = BoardImport.decode(BoardImport.encode(document))
        assertTrue(again.extra.containsKey("transcriptNote"))
    }

    @Test
    fun wrongFormatIsRejected() {
        val text = sample().replace(BOARD_IMPORT_FORMAT, "bestwishes.board/v0")
        val report = BoardImport.validate(BoardImport.decode(text))
        assertFalse(report.isValid)
        assertTrue(report.errors.any { it.contains("bestwishes.board/v1") })
    }

    @Test
    fun duplicateCellIdsAndOverlappingPositionsAreListed() {
        val text = """
            {"format":"$BOARD_IMPORT_FORMAT","profile":{"homeBoard":"home","grid":{"rows":2,"cols":2}},
             "boards":[{"id":"home","title":"Home","cells":[
                {"id":"a","row":0,"col":0,"type":"word","label":"a"},
                {"id":"a","row":0,"col":1,"type":"word","label":"a2"},
                {"id":"b","row":0,"col":0,"type":"word","label":"b"}
             ]}]}
        """.trimIndent()
        val report = BoardImport.validate(BoardImport.decode(text))
        assertTrue(report.errors.any { it.contains("Duplicate cell id") })
        assertTrue(report.errors.any { it.contains("two cells at row 0, column 0") })
    }

    @Test
    fun missingFolderTargetAndCellOutsideGridAreListed() {
        val text = """
            {"format":"$BOARD_IMPORT_FORMAT","profile":{"homeBoard":"home","grid":{"rows":1,"cols":1}},
             "boards":[{"id":"home","title":"Home","cells":[
                {"id":"food","row":0,"col":0,"type":"folder","label":"Food"},
                {"id":"out","row":5,"col":5,"type":"word","label":"out"}
             ]}]}
        """.trimIndent()
        val report = BoardImport.validate(BoardImport.decode(text))
        assertTrue(report.errors.any { it.contains("missing a target") })
        assertTrue(report.errors.any { it.contains("does not fit") })
        assertTrue(report.errors.size >= 2)
    }

    @Test
    fun invalidImportLeavesTheStoredBoardUnchanged() {
        val file = Files.createTempDirectory("hv-imp-").toFile().resolve("import.json")
        val store = FileImportedBoardStore(file)
        val good = BoardImport.decodeAndValidate(sample())
        store.write(good)
        try {
            store.write(BoardImport.decode(sample().replace(BOARD_IMPORT_FORMAT, "nope")))
            throw AssertionError("expected reject")
        } catch (_: BoardImportException) { }
        assertEquals("home", store.read()!!.profile.homeBoard)
    }

    @Test
    fun importedLayoutKeepsExactPositionsIncludingEmptyCells() {
        val document = BoardImport.decodeAndValidate(sample())
        val home = ImportedBoard.layout(document, "home", ImportedBoard.colorSettings(document.profile))!!
        assertEquals(6, home.cols)
        assertEquals(6, home.rows)
        assertEquals(36, home.slots.size)
        val want = home.slots.first { it.item?.displayName == "I want" }
        assertEquals("want", want.item?.slug)
        assertEquals("food", (want.item as com.davidgeorgehope.hopesvoice.data.BoardItem.Folder).folder.targetId)
        assertEquals(0, want.row)
        assertEquals(0, want.col)
        val help = home.slots.first { it.item?.slug == "help" }
        assertEquals(0, help.row)
        assertEquals(1, help.col)
        val things = home.slots.first { it.item?.displayName == "Things" }
        assertEquals(1, things.row)
        assertEquals(2, things.col)
        assertEquals(4, home.visibleItems().size)
        val food = ImportedBoard.layout(document, "food", ImportedBoard.colorSettings(document.profile))!!
        assertEquals("water", food.slots.first { it.item != null }.item!!.slug)
        assertEquals(0, food.slots.first { it.item != null }.row)
        assertEquals(1, food.slots.first { it.item != null }.col)
    }

    @Test
    fun exportRoundTripsAndStaysValid() {
        val document = BoardImport.decodeAndValidate(sample())
        val again = BoardImport.decodeAndValidate(BoardImport.encode(document))
        assertEquals(document.profile.homeBoard, again.profile.homeBoard)
        assertEquals(document.boards.map { it.id }, again.boards.map { it.id })
        assertEquals(document.boards[0].cells.map { it.id }, again.boards[0].cells.map { it.id })
        assertTrue(again.profile.folderBehavior.returnHomeAfterSelection)
    }

    @Test
    fun folderAddToMessageHonorsFlagAndWordClass() {
        val document = BoardImport.decodeAndValidate(sample())
        val want = document.boards[0].cells.first { it.id == "want" }
        assertTrue(BoardImport.folderAddsToMessage(want, document.profile.folderBehavior))
        val things = document.boards[0].cells.first { it.id == "things" }
        assertFalse(BoardImport.folderAddsToMessage(things, document.profile.folderBehavior))
    }
}
