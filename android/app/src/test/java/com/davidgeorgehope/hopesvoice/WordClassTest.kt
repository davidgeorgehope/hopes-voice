package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BoardImportCell
import com.davidgeorgehope.hopesvoice.data.ColorMode
import com.davidgeorgehope.hopesvoice.data.ColorSettings
import com.davidgeorgehope.hopesvoice.data.WordClass
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WordClassTest {
    @Test
    fun coreWordsGetTheirFitzgeraldClass() {
        assertEquals(WordClass.PRONOUN, WordClass.guess("I"))
        assertEquals(WordClass.PRONOUN, WordClass.guess("Mommy"))
        assertEquals(WordClass.VERB, WordClass.guess("want"))
        assertEquals(WordClass.VERB, WordClass.guess("go"))
        assertEquals(WordClass.VERB, WordClass.guess("help"))
        assertEquals(WordClass.ADJECTIVE, WordClass.guess("more"))
        assertEquals(WordClass.NEGATION, WordClass.guess("stop"))
        assertEquals(WordClass.SOCIAL, WordClass.guess("please"))
        assertEquals(WordClass.QUESTION, WordClass.guess("where"))
        assertEquals(WordClass.NOUN, WordClass.guess("juice"))
    }

    @Test
    fun importNamesAndSynonyms() {
        assertEquals(WordClass.VERB, WordClass.fromImportName("verb"))
        assertEquals(WordClass.ADJECTIVE, WordClass.fromImportName(" ADJ "))
        assertEquals(WordClass.PRONOUN, WordClass.fromImportName("people"))
        assertNull(WordClass.fromImportName("gibberish"))
        assertNull(WordClass.fromImportName(null))
    }

    @Test
    fun defaultBoardColorsByWordTypeUnlessTurnedOff() {
        val settings = ColorSettings.DEFAULT
        assertTrue(settings.usesFitzgerald)
        assertEquals(ColorMode.BORDER, settings.mode)
        assertEquals("93C47D", settings.styleFor("want", "want").borderHex)
        assertEquals("FFFFFF", settings.styleFor("want", "want").backgroundHex)
        assertEquals("FFD966", settings.styleFor("juice", "juice").borderHex)
        assertEquals("FFE599", settings.styleFor("i", "I").borderHex)

        val off = settings.copy(scheme = "custom")
        assertEquals("FCFCF7", off.styleFor("want", "want").backgroundHex)
        assertEquals("1C1A17", off.styleFor("want", "want").borderHex)
    }

    @Test
    fun customPaletteAndCaregiverColorWin() {
        val settings = ColorSettings(colors = mapOf("verb" to "#00FF00"), mode = ColorMode.FILL)
        assertEquals("00FF00", settings.styleFor("want", "want").backgroundHex)

        val picked = settings.copy(styles = mapOf("juice" to com.davidgeorgehope.hopesvoice.data.CellStyle("123456", "000000")))
        assertEquals("123456", picked.styleFor("juice", "juice").backgroundHex)
        assertEquals("000000", picked.styleFor("juice", "juice").borderHex)
    }

    @Test
    fun fitzgeraldImportFillsCellsWithoutAnExplicitColor() {
        val fill = ColorSettings(mode = ColorMode.FILL, colors = mapOf("noun" to "#FFAA00"))
        fun cell(label: String, pos: String?, bg: String? = null): BoardImportCell {
            val posField = if (pos == null) "" else ",\"pos\":\"$pos\""
            val bgField = if (bg == null) "" else ",\"bg\":\"$bg\""
            val json = "{" +
                "\"format\":\"bestwishes.board/v1\"," +
                "\"profile\":{\"homeBoard\":\"home\",\"grid\":{\"rows\":1,\"cols\":1}}," +
                "\"boards\":[{\"id\":\"home\",\"title\":\"Home\",\"cells\":[" +
                "{\"id\":\"$label\",\"row\":0,\"col\":0,\"type\":\"word\",\"label\":\"$label\"$posField$bgField}]}]}"
            return BoardImport.decode(json).boards.first().cells.first()
        }
        assertEquals("93C47D", fill.styleForImportCell(cell("eat", "verb")).backgroundHex)
        assertEquals("FFAA00", fill.styleForImportCell(cell("ball", "noun")).backgroundHex)
        assertEquals("FFE599", fill.styleForImportCell(cell("I", null)).backgroundHex)
        assertEquals("ABCDEF", fill.styleForImportCell(cell("eat", "verb", "#ABCDEF")).backgroundHex)
        val custom = fill.copy(scheme = "custom")
        assertEquals("FCFCF7", custom.styleForImportCell(cell("eat", "verb")).backgroundHex)
    }
}
