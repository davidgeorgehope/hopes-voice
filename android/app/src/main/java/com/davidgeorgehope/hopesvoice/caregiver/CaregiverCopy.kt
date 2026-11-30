package com.davidgeorgehope.hopesvoice.caregiver

/** Short on-screen copy for caregiver unlock. Never includes the PIN itself. */
object CaregiverCopy {
    fun pinMessage(mode: CaregiverMode): String? {
        if (!mode.awaitingPIN) return null
        return when (mode.lastPINResult) {
            CaregiverPINResult.REJECTED ->
                "That PIN did not match. ${mode.remainingPINAttempts} tries left."
            CaregiverPINResult.LOCKED_OUT ->
                "PIN is locked after too many tries."
            CaregiverPINResult.INVALID ->
                "Enter exactly 4 digits."
            else -> "Enter the 4-digit caregiver PIN."
        }
    }
}
