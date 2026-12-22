package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.TileLayout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Phone tile layout (#181): tests/shared/cases/phone-tiles.json, the same data iOS BoardChromeSharedCasesTests checks. */
class TileLayoutTest {
    private val shared = Json.parseToJsonElement(File("../../tests/shared/cases/phone-tiles.json").readText()).jsonObject

    @Test
    fun constantsMatchTheSharedSpec() {
        val c = shared["compact"]!!.jsonObject
        assertEquals(c["gridPadding"]!!.jsonPrimitive.double, TileLayout.GRID_PADDING, 0.0)
        assertEquals(c["gridSpacing"]!!.jsonPrimitive.double, TileLayout.GRID_SPACING, 0.0)
        assertEquals(c["highlightStroke"]!!.jsonPrimitive.double, TileLayout.HIGHLIGHT_STROKE, 0.0)
        assertEquals(c["minimumCellHeight"]!!.jsonPrimitive.double, TileLayout.MIN_CELL_HEIGHT, 0.0)
        assertEquals(c["maxCellSide"]!!.jsonPrimitive.double, TileLayout.MAX_CELL_SIDE, 0.0)
        assertEquals(c["cellTitleSize"]!!.jsonPrimitive.double, TileLayout.TITLE_SIZE, 0.0)
        val a = shared["aspect"]!!.jsonObject
        assertEquals(a["min"]!!.jsonPrimitive.double, TileLayout.MIN_ASPECT, 0.0)
        assertEquals(a["max"]!!.jsonPrimitive.double, TileLayout.MAX_ASPECT, 0.0)
        val l = shared["label"]!!.jsonObject
        assertEquals(l["lineLimit"]!!.jsonPrimitive.int, TileLayout.LABEL_LINES)
        assertEquals(l["minimumScale"]!!.jsonPrimitive.double, TileLayout.LABEL_MIN_SCALE, 0.0)
        assertEquals(l["verticalPadding"]!!.jsonPrimitive.double, TileLayout.LABEL_VERTICAL_PADDING, 0.0)
    }

    @Test
    fun cellWidthCases() {
        val cases = shared["cellWidth"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 10)
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            assertEquals(id, c["expect"]!!.jsonPrimitive.double, TileLayout.cellWidth(c["width"]!!.jsonPrimitive.double, c["columns"]!!.jsonPrimitive.int), 1e-9)
        }
    }

    @Test
    fun cellHeightCases() {
        val cases = shared["cellHeight"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.size >= 6)
        val vp = TileLayout.GRID_PADDING + TileLayout.HIGHLIGHT_STROKE
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            val h = TileLayout.cellHeight(c["available"]!!.jsonPrimitive.double, c["rows"]!!.jsonPrimitive.int, c["cellWidth"]!!.jsonPrimitive.double)
            assertEquals(id, c["expect"]!!.jsonPrimitive.double, h, 1e-9)
            assertEquals(id, c["rowsThatFit"]!!.jsonPrimitive.int, TileLayout.rowsThatFit(c["available"]!!.jsonPrimitive.double, h, vp, TileLayout.GRID_SPACING))
        }
    }

    @Test
    fun aLongWordShrinksToFitButNeverBelowTheFloor() {
        val base = TileLayout.TITLE_SIZE
        assertEquals(1.0, TileLayout.labelScale("I", 57.0, base), 0.0)
        val social = TileLayout.labelScale("Social Skills", 57.0, base)
        assertTrue("two short words wrap, they only shrink a little: $social", social in 0.7..1.0)
        assertEquals(TileLayout.LABEL_MIN_SCALE, TileLayout.labelScale("Extraordinarily", 57.0, base), 0.0)
        assertTrue(TileLayout.labelScale("trick-or-treat", 57.0, base) > TileLayout.labelScale("trickortreat", 57.0, base))
    }

    @Test
    fun landscapeImportedBoardFitsAllViewportRows() {
        val folded = TileLayout.landscapeImportedCellHeight(
            available = 313.0,
            rows = 4,
            cellWidth = 103.0,
            verticalPadding = 15.0,
            spacing = 8.0,
            compact = true,
        )
        assertEquals(4, TileLayout.rowsThatFit(313.0, folded, 15.0, 8.0))
        assertTrue(folded >= TileLayout.MIN_LANDSCAPE_CELL_HEIGHT_COMPACT)

        val unfolded = TileLayout.landscapeImportedCellHeight(
            available = 519.0,
            rows = 4,
            cellWidth = 143.0,
            verticalPadding = 0.0,
            spacing = 8.0,
            compact = false,
        )
        assertEquals(4, TileLayout.rowsThatFit(519.0, unfolded, 0.0, 8.0))
        assertTrue(unfolded >= TileLayout.MIN_LANDSCAPE_CELL_HEIGHT_REGULAR)

        val tablet = TileLayout.landscapeImportedCellHeight(
            available = 580.0,
            rows = 4,
            cellWidth = 173.0,
            verticalPadding = 0.0,
            spacing = 8.0,
            compact = false,
        )
        assertEquals(4, TileLayout.rowsThatFit(580.0, tablet, 0.0, 8.0))
        assertTrue(tablet >= TileLayout.MIN_LANDSCAPE_CELL_HEIGHT_REGULAR)
    }
}
