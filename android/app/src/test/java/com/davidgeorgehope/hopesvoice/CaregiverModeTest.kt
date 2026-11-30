package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverPIN
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverPINResult
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverUnlockResult
import com.davidgeorgehope.hopesvoice.caregiver.MemoryPINStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CaregiverPINTest {
    @Test
    fun validPinIsFourDigits() {
        assertTrue(CaregiverPIN.isValid("1234"))
        assertFalse(CaregiverPIN.isValid("123"))
        assertFalse(CaregiverPIN.isValid("12345"))
        assertFalse(CaregiverPIN.isValid("12ab"))
        assertFalse(CaregiverPIN.isValid(""))
    }

    @Test
    fun recordMatchesOnlyTheSamePin() {
        val record = CaregiverPIN.Record.make("2468")
        assertTrue(record.matches("2468"))
        assertFalse(record.matches("2467"))
        assertFalse(record.matches("24680"))
        val again = CaregiverPIN.Record.decode(record.encode())
        assertTrue(again!!.matches("2468"))
        assertFalse(again.matches("0000"))
    }
}

class CaregiverModeTest {
    private fun mode(): CaregiverMode = CaregiverMode(MemoryPINStore())

    @Test
    fun startsInKidModeAndUnlocksWithoutPin() {
        val mode = mode()
        assertFalse(mode.isCaregiver)
        assertFalse(mode.showsCaregiverChrome)
        assertFalse(mode.showsProfileSwitcher)
        assertEquals(CaregiverUnlockResult.UNLOCKED, mode.unlock())
        assertTrue(mode.isCaregiver)
        assertTrue(mode.showsCaregiverChrome)
        assertTrue(mode.showsProfileSwitcher)
        mode.lock()
        assertFalse(mode.isCaregiver)
        assertFalse(mode.showsCaregiverChrome)
    }

    @Test
    fun pinGatesUnlockAndRejectsWrongGuesses() {
        val mode = mode()
        mode.unlock()
        assertTrue(mode.setPIN("1357"))
        mode.lock()

        assertEquals(CaregiverUnlockResult.NEEDS_PIN, mode.unlock())
        assertTrue(mode.awaitingPIN)
        assertFalse(mode.isCaregiver)

        assertEquals(CaregiverPINResult.REJECTED, mode.submitPIN("0000"))
        assertFalse(mode.isCaregiver)
        assertEquals(4, mode.remainingPINAttempts)

        assertEquals(CaregiverPINResult.ACCEPTED, mode.submitPIN("1357"))
        assertTrue(mode.isCaregiver)
        assertFalse(mode.awaitingPIN)
        assertEquals(5, mode.remainingPINAttempts)
    }

    @Test
    fun fiveWrongPinsLockOutAndClearPinRequiresCaregiver() {
        val mode = mode()
        mode.unlock()
        mode.setPIN("9999")
        mode.lock()
        mode.unlock()
        repeat(4) { assertEquals(CaregiverPINResult.REJECTED, mode.submitPIN("1111")) }
        assertEquals(CaregiverPINResult.LOCKED_OUT, mode.submitPIN("1111"))
        assertTrue(mode.isPINLockedOut)
        assertEquals(CaregiverUnlockResult.LOCKED_OUT, mode.unlock())
        // Even the correct PIN is refused after lockout until a caregiver session clears it.
        assertEquals(CaregiverPINResult.LOCKED_OUT, mode.submitPIN("9999"))
        assertFalse(mode.clearPIN())
        assertTrue(mode.hasPIN)
    }

    @Test
    fun onlyCaregiverCanSetOrClearPin() {
        val mode = mode()
        assertFalse(mode.setPIN("1234"))
        assertFalse(mode.hasPIN)
        mode.unlock()
        assertTrue(mode.setPIN("1234"))
        assertTrue(mode.hasPIN)
        assertTrue(mode.clearPIN())
        assertFalse(mode.hasPIN)
        mode.lock()
        assertEquals(CaregiverUnlockResult.UNLOCKED, mode.unlock())
    }
}
