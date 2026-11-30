package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.MessageVolume
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MessageVolumeTest {
    @Test
    fun softIsQuieterThanNormalAndLoudIsTheCap() {
        assertTrue(MessageVolume.SOFT.output < MessageVolume.NORMAL.output)
        assertTrue(MessageVolume.NORMAL.output < MessageVolume.LOUD.output)
        assertEquals(MessageVolume.HEARING_CAP, MessageVolume.LOUD.output)
        assertEquals(1.0f, MessageVolume.HEARING_CAP)
    }

    @Test
    fun clampNeverExceedsTheHearingCap() {
        assertEquals(1.0f, MessageVolume.clamped(1.5f))
        assertEquals(0f, MessageVolume.clamped(-0.2f))
        assertEquals(0.55f, MessageVolume.clamped(0.55f), 0.0001f)
    }

    @Test
    fun plainLanguageNames() {
        assertEquals("Soft", MessageVolume.SOFT.title)
        assertEquals("Normal", MessageVolume.NORMAL.title)
        assertEquals("Loud", MessageVolume.LOUD.title)
        assertEquals(3, MessageVolume.entries.size)
    }

    @Test
    fun defaultProfileHidesTheControl() {
        assertFalse(ProfilePreferences.DEFAULT.showMessageVolume)
    }
}
