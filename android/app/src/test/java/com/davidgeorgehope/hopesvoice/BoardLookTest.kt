package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardLook
import com.davidgeorgehope.hopesvoice.data.BOARD_IMPORT_FORMAT
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarStyle
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Board background color and message bar style (#169): shared cases in tests/shared/cases/board-look.json, plus persistence. */
class BoardLookTest {
    private val cases = Json.parseToJsonElement(File("../../tests/shared/cases/board-look.json").readText()).jsonObject

    @Test
    fun sharedSwatchesAndTypedColors() {
        val swatches = cases["swatches"]!!.jsonArray.map { it.jsonObject }
        assertEquals(swatches.map { it["hex"]!!.jsonPrimitive.content to it["name"]!!.jsonPrimitive.content }, BoardLook.SWATCHES)
        for (hex in BoardLook.SWATCHES.map { it.first }) assertEquals(hex, BoardLook.normalized(hex))
        for (c in cases["normalize"]!!.jsonArray.map { it.jsonObject }) {
            val expect = c["expect"]!!.let { if (it is JsonNull) null else it.jsonPrimitive.content }
            assertEquals(c["raw"]!!.jsonPrimitive.content, expect, BoardLook.normalized(c["raw"]!!.jsonPrimitive.content))
        }
        assertEquals(cases["bar_styles"]!!.jsonArray.map { it.jsonPrimitive.content }, MessageBarStyle.entries.map { it.encode() })
        assertEquals(cases["compact_bar_hex"]!!.jsonPrimitive.content, MessageBarStyle.COMPACT_BAR_HEX)
    }

    @Test
    fun pickedBackgroundAndBarStyleSurviveRelaunchPerProfileAndATypoKeepsTheOldColor() = runTest {
        val root = Files.createTempDirectory("hv-look-").toFile()
        suspend fun launch(profile: String) = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
            preferences = FileProfilePreferencesStore(File(root, "$profile/preferences.json")),
        ).also { it.restoreLastBoard() }

        val one = launch("child1")
        val defaults = cases["defaults"]!!.jsonObject
        assertEquals(defaults["background"]!!.jsonPrimitive.content, one.state.boardBackgroundHex)
        assertEquals(defaults["bar"]!!.jsonPrimitive.content, one.state.messageBarStyle.encode())
        assertTrue(one.setBoardBackground("E8F1FB"))
        assertFalse("a typo keeps the previous color", one.setBoardBackground("F2F2"))
        one.setMessageBarStyle(MessageBarStyle.COMPACT_BLUE)
        assertTrue(launch("child2").setBoardBackground("#fff6d6"))

        val again = launch("child1")
        assertEquals("E8F1FB", again.state.boardBackgroundHex)
        assertEquals(MessageBarStyle.COMPACT_BLUE, again.state.messageBarStyle)
        assertEquals("FFF6D6", launch("child2").state.boardBackgroundHex)
        assertEquals(MessageBarStyle.COMPACT_BLUE, launch("child2").state.messageBarStyle)
    }

    @Test
    fun sharedImportCases() {
        for (c in cases["import"]!!.jsonArray.map { it.jsonObject }) {
            val profile = c["profile"]!!.jsonObject
            val bar = profile["messageBar"]?.jsonObject
            val look = BoardLook.fromImport(
                background = profile["background"]?.jsonPrimitive?.content,
                barStyle = bar?.get("style")?.jsonPrimitive?.content,
                barBackground = bar?.get("background")?.jsonPrimitive?.content,
                extra = profile["extra"]?.jsonObject?.mapValues { it.value.jsonPrimitive.content }.orEmpty(),
            )
            val expect = c["expect"]!!.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            assertEquals(id, expect["background"]!!.jsonPrimitive.content, look.backgroundHex)
            assertEquals(id, expect["bar"]!!.jsonPrimitive.content, look.barStyle.encode())
        }
    }

    @Test
    fun importingABoardBringsItsLookAndRemovingItGoesBackToTheDefault() = runTest {
        val s = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker())
        s.restoreLastBoard()
        val doc = com.davidgeorgehope.hopesvoice.data.BoardImport.decodeAndValidate(File("../../tests/shared/fixtures/folders.bestwishes.json").readText())
        s.importBoard(doc)
        assertEquals("E8DBC2", s.state.boardBackgroundHex)
        assertEquals(MessageBarStyle.STANDARD, s.state.messageBarStyle)
        s.clearImport()
        assertEquals(BoardLook.DEFAULT_BACKGROUND, s.state.boardBackgroundHex)
        assertEquals(MessageBarStyle.COMPACT_BLUE, s.state.messageBarStyle)
    }

    @Test
    fun anImportedProfileDescribingTheBlueBarAndABlackCanvasGetsThem() = runTest {
        // As iOS ProfileSettings.fromImport: extra.messageBarLook / textBelowImages=false mean the solid blue bar,
        // extra.backgroundColor is a color name or hex.
        val json = """
            {"format":"$BOARD_IMPORT_FORMAT","profile":{"homeBoard":"home","grid":{"rows":1,"cols":1},
              "messageBar":{"enabled":true,"clearAfterSpeak":true},
              "extra":{"messageBarLook":"Solid blue #0000CB strip; an X button deletes the last word.","textBelowImages":false,"backgroundColor":"black"}},
             "boards":[{"id":"home","title":"Home","cells":[{"id":"go","row":0,"col":0,"type":"word","label":"go"}]}]}
        """.trimIndent()
        val s = BoardSession(repository = BundledFixtures.repository(), speaker = RecordingSpeaker())
        s.restoreLastBoard()
        s.importBoard(com.davidgeorgehope.hopesvoice.data.BoardImport.decodeAndValidate(json))
        s.loadHome()
        assertEquals(MessageBarStyle.COMPACT_BLUE, s.state.messageBarStyle)
        assertEquals("000000", s.state.boardBackgroundHex)
    }
}
