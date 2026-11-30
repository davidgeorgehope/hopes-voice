package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.KioskGuidance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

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
}
