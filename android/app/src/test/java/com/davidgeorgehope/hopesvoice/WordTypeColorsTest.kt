package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.ColorMode
import com.davidgeorgehope.hopesvoice.data.ColorSettings
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.WordClass
import com.davidgeorgehope.hopesvoice.data.WordTypeColors
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Caregiver word-type colors (#1): the shared cases in tests/shared/cases/word-type-colors.json, plus persistence. */
class WordTypeColorsTest {
    private val cases = Json.parseToJsonElement(File("../../tests/shared/cases/word-type-colors.json").readText()).jsonObject

    private fun JsonObject.strings(): Map<String, String> = mapValues { it.value.jsonPrimitive.content }

    @Test
    fun standardColorsMatchTheSharedKey() {
        val standard = cases["standard"]!!.jsonObject.strings()
        assertEquals(standard, WordClass.entries.associate { it.importName to it.defaultHex })
    }

    @Test
    fun sharedCases() {
        for (c in cases["cases"]!!.jsonArray.map { it.jsonObject }) {
            val id = c["id"]!!.jsonPrimitive.content
            val colors = c["colors"]!!.jsonObject.strings()
            val type = c["type"]?.jsonPrimitive?.content?.let { WordClass.fromImportName(it)!! }
            when (c["op"]!!.jsonPrimitive.content) {
                "set" -> assertEquals(id, c["expect"]!!.jsonObject.strings(), WordTypeColors.setting(c["value"]!!.jsonPrimitive.content, type!!, colors))
                "standard" -> assertEquals(id, c["expect"]!!.jsonObject.strings(), WordTypeColors.standard(colors))
                "has_custom" -> assertEquals(id, c["expect_bool"]!!.jsonPrimitive.boolean, WordTypeColors.hasCustomColors(colors))
                "hex" -> assertEquals(id, c["expect_hex"]!!.jsonPrimitive.content, WordTypeColors.hex(type!!, colors))
                else -> error("unknown op in $id")
            }
        }
    }

    @Test
    fun aPickedColorSurvivesRelaunchPerProfileAndColorsTheBoard() {
        val root = Files.createTempDirectory("hv-wtc-").toFile()
        val child1 = FileProfilePreferencesStore(File(root, "child1/preferences.json"))
        val child2 = FileProfilePreferencesStore(File(root, "child2/preferences.json"))
        val p1 = child1.read()
        child1.write(p1.copy(colors = p1.colors.copy(colors = WordTypeColors.setting("#12ab34", WordClass.VERB, p1.colors.colors))))

        val again1 = FileProfilePreferencesStore(File(root, "child1/preferences.json")).read().colors
        assertEquals("12AB34", again1.colors["verb"])
        assertEquals("12AB34", again1.styleFor("want", "want").borderHex)
        assertEquals("12AB34", again1.copy(mode = ColorMode.FILL).styleFor("want", "want").backgroundHex)
        assertEquals(WordClass.NOUN.defaultHex, WordTypeColors.hex(WordClass.NOUN, again1.colors))
        val again2 = child2.read().colors
        assertEquals(null, again2.colors["verb"])
        assertEquals(WordClass.VERB.defaultHex, again2.styleFor("want", "want").borderHex)
        assertEquals(ColorSettings.DEFAULT.scheme, WordClass.FITZGERALD_SCHEME)
    }
}
