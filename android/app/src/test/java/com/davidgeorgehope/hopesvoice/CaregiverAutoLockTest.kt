package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode
import com.davidgeorgehope.hopesvoice.caregiver.MemoryPINStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Caregiver mode goes back to kid mode after idle minutes (#166). Mirrors iOS CaregiverPINTests auto-lock cases. */
class CaregiverAutoLockTest {
    private val dir: File = Files.createTempDirectory("hv-autolock-").toFile()
    private fun mode() = CaregiverMode(pinStore = MemoryPINStore(), autoLockFile = File(dir, "caregiver-autolock"))
    private val now = 1_000_000L

    @Test
    fun offByDefaultWithTheIosChoices() {
        assertEquals(listOf(0, 1, 2, 5, 10, 15), CaregiverMode.AUTO_LOCK_MINUTE_CHOICES)
        assertEquals(0, mode().autoLockMinutes)
    }

    @Test
    fun minutesSurviveARelaunch() {
        mode().autoLockMinutes = 5
        assertEquals(5, mode().autoLockMinutes)
        assertEquals(300_000L, mode().autoLockMs)
    }

    @Test
    fun autoLockAfterIdle() {
        val m = mode()
        m.unlock()
        m.autoLockMs = 60_000
        m.noteInteraction(now)
        assertFalse(m.shouldAutoLock(now + 59_000))
        assertTrue(m.shouldAutoLock(now + 60_000))
        m.noteInteraction(now + 50_000)
        assertFalse(m.shouldAutoLock(now + 100_000))
        assertTrue(m.shouldAutoLock(now + 110_000))
    }

    @Test
    fun autoLockOffOrKidModeNeverFires() {
        val m = mode()
        m.unlock()
        m.noteInteraction(now)
        assertFalse(m.shouldAutoLock(now + 10_000_000))
        m.autoLockMinutes = 1
        m.lock()
        assertFalse(m.shouldAutoLock(now + 10_000_000))
    }
}
