package com.davidgeorgehope.hopesvoice.caregiver

import java.io.File

/**
 * Kid mode vs caregiver mode. Caregiver chrome stays hidden until the lock
 * opens, and an optional PIN can gate that unlock.
 */
class CaregiverMode(
    private val pinStore: PINStore,
    private val attemptsFile: File? = null,
    /** Device-wide auto-lock setting, as iOS keeps it in app defaults (#166). */
    private val autoLockFile: File? = null,
) {
    var isCaregiver: Boolean = false
        private set

    /** Idle time before caregiver mode returns to kid mode; 0 is off (the default). */
    var autoLockMs: Long = loadAutoLock()
        set(value) {
            field = maxOf(0L, value)
            autoLockFile?.let { f -> f.parentFile?.mkdirs(); f.writeText(field.toString()) }
        }

    var autoLockMinutes: Int
        get() = if (autoLockMs <= 0) 0 else Math.round(autoLockMs / 60_000.0).toInt()
        set(value) { autoLockMs = maxOf(0, value) * 60_000L }

    private var lastInteractionMs: Long = System.currentTimeMillis()

    fun noteInteraction(atMs: Long = System.currentTimeMillis()) {
        lastInteractionMs = atMs
    }

    fun shouldAutoLock(nowMs: Long = System.currentTimeMillis()): Boolean =
        isCaregiver && autoLockMs > 0 && nowMs - lastInteractionMs >= autoLockMs

    private fun loadAutoLock(): Long = autoLockFile?.takeIf { it.isFile }?.readText()?.trim()?.toLongOrNull()?.coerceAtLeast(0L) ?: 0L

    companion object {
        val AUTO_LOCK_MINUTE_CHOICES = listOf(0, 1, 2, 5, 10, 15)
    }

    var awaitingPIN: Boolean = false
        private set

    var lastPINResult: CaregiverPINResult? = null
        private set

    var failedAttempts: Int = loadAttempts()
        private set

    val hasPIN: Boolean get() = pinStore.read() != null

    val isPINLockedOut: Boolean get() = hasPIN && failedAttempts >= CaregiverPIN.MAX_ATTEMPTS

    val remainingPINAttempts: Int get() = maxOf(0, CaregiverPIN.MAX_ATTEMPTS - failedAttempts)

    val showsCaregiverChrome: Boolean get() = isCaregiver

    val showsProfileSwitcher: Boolean get() = isCaregiver

    val showsSettings: Boolean get() = isCaregiver

    val showsLockControl: Boolean get() = true

    fun unlock(): CaregiverUnlockResult {
        if (isCaregiver) return CaregiverUnlockResult.UNLOCKED
        if (isPINLockedOut) {
            awaitingPIN = true
            lastPINResult = CaregiverPINResult.LOCKED_OUT
            return CaregiverUnlockResult.LOCKED_OUT
        }
        if (!hasPIN) {
            isCaregiver = true
            noteInteraction()
            awaitingPIN = false
            lastPINResult = null
            return CaregiverUnlockResult.UNLOCKED
        }
        awaitingPIN = true
        lastPINResult = null
        return CaregiverUnlockResult.NEEDS_PIN
    }

    fun submitPIN(pin: String): CaregiverPINResult {
        if (!hasPIN) {
            lastPINResult = CaregiverPINResult.INVALID
            return lastPINResult!!
        }
        if (isPINLockedOut) {
            lastPINResult = CaregiverPINResult.LOCKED_OUT
            return lastPINResult!!
        }
        if (!CaregiverPIN.isValid(pin)) {
            lastPINResult = CaregiverPINResult.INVALID
            return lastPINResult!!
        }
        val record = pinStore.read()
        if (record != null && record.matches(pin)) {
            failedAttempts = 0
            persistAttempts()
            isCaregiver = true
            noteInteraction()
            awaitingPIN = false
            lastPINResult = CaregiverPINResult.ACCEPTED
            return lastPINResult!!
        }
        failedAttempts += 1
        persistAttempts()
        lastPINResult = if (isPINLockedOut) CaregiverPINResult.LOCKED_OUT else CaregiverPINResult.REJECTED
        return lastPINResult!!
    }

    fun cancelPIN() {
        awaitingPIN = false
        lastPINResult = null
    }

    fun lock() {
        isCaregiver = false
        awaitingPIN = false
        lastPINResult = null
    }

    fun setPIN(pin: String): Boolean {
        if (!isCaregiver) return false
        if (!CaregiverPIN.isValid(pin)) return false
        pinStore.write(CaregiverPIN.Record.make(pin))
        failedAttempts = 0
        persistAttempts()
        return true
    }

    fun clearPIN(): Boolean {
        if (!isCaregiver) return false
        pinStore.delete()
        failedAttempts = 0
        persistAttempts()
        return true
    }

    private fun persistAttempts() {
        val file = attemptsFile ?: return
        file.parentFile?.mkdirs()
        file.writeText(failedAttempts.toString())
    }

    private fun loadAttempts(): Int {
        val file = attemptsFile ?: return 0
        if (!file.isFile) return 0
        return file.readText().trim().toIntOrNull()?.coerceAtLeast(0) ?: 0
    }
}
