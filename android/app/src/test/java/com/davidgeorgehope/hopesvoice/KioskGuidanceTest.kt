package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.KioskGuidance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

class KioskGuidanceTest {
    @Test
    fun stepsExplainScreenPinningWithoutKioskJargon() {
        assertEquals("Keep the board on screen", KioskGuidance.TITLE)
        assertEquals(4, KioskGuidance.STEPS.size)
        assertTrue(KioskGuidance.INTRO.contains("Screen pinning"))
        assertFalse(KioskGuidance.INTRO.contains("MDM", ignoreCase = true))
        assertTrue(KioskGuidance.STEPS[1].contains("PIN"))
        assertTrue(KioskGuidance.STEPS[3].contains("unpin"))
        assertEquals("Start pinning", KioskGuidance.START_LABEL)
    }

    @Test
    fun talkBackNamesAndTargets() {
        assertEquals("juice", KioskGuidance.descriptionForTile(false, "juice"))
        assertEquals("Folder Food", KioskGuidance.descriptionForTile(true, "Food"))
        assertEquals("Message word want", KioskGuidance.descriptionForChip("want"))
        assertTrue(KioskGuidance.minimumTouchTargetDp() >= 48)
        assertTrue(KioskGuidance.ACCESSIBILITY_NOTES.size >= 4)
        assertTrue(KioskGuidance.TALKBACK_INTRO.contains("TalkBack"))
    }

    /** tests/shared/cases/kiosk-guidance.json (#170): the shape iOS CaregiverHelpTests also checks. */
    @Test
    fun sharedGuidanceCases() {
        val shared = Json.parseToJsonElement(File("../../tests/shared/cases/kiosk-guidance.json").readText()).jsonObject
        val mine = shared["android"]!!.jsonObject
        assertEquals(shared["title"]!!.jsonPrimitive.content, KioskGuidance.TITLE)
        assertTrue(KioskGuidance.STEPS.size >= shared["minSteps"]!!.jsonPrimitive.int)
        assertTrue(KioskGuidance.INTRO.contains(mine["feature"]!!.jsonPrimitive.content))
        assertTrue(KioskGuidance.STEPS.last().contains(mine["lastStepMentions"]!!.jsonPrimitive.content))
        for (word in shared["forbidden"]!!.jsonArray.map { it.jsonPrimitive.content }) {
            assertFalse(word, (listOf(KioskGuidance.INTRO) + KioskGuidance.STEPS).any { it.contains(word, ignoreCase = true) })
        }
        assertTrue(KioskGuidance.START_LABEL.isNotEmpty())
    }
}
