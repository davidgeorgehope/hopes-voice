package com.davidgeorgehope.hopesvoice.caregiver

import java.io.File
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64

/** 4-digit caregiver PIN helpers. The PIN itself is never logged. */
object CaregiverPIN {
    const val LENGTH = 4
    const val MAX_ATTEMPTS = 5

    fun isValid(pin: String): Boolean =
        pin.length == LENGTH && pin.all { it.isDigit() }

    fun hash(pin: String, salt: ByteArray): ByteArray {
        val md = MessageDigest.getInstance("SHA-256")
        md.update(salt)
        md.update(pin.toByteArray(Charsets.UTF_8))
        return md.digest()
    }

    data class Record(val salt: ByteArray, val hash: ByteArray) {
        fun matches(pin: String): Boolean = equal(hash(pin, salt), hash)

        fun encode(): String =
            Base64.getEncoder().encodeToString(salt) + ":" +
                Base64.getEncoder().encodeToString(hash)

        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is Record) return false
            return salt.contentEquals(other.salt) && hash.contentEquals(other.hash)
        }

        override fun hashCode(): Int = 31 * salt.contentHashCode() + hash.contentHashCode()

        companion object {
            fun make(pin: String, random: SecureRandom = SecureRandom()): Record {
                require(isValid(pin)) { "PIN must be exactly $LENGTH digits" }
                val salt = ByteArray(16)
                random.nextBytes(salt)
                return Record(salt = salt, hash = hash(pin, salt))
            }

            fun decode(text: String): Record? {
                val parts = text.trim().split(":")
                if (parts.size != 2) return null
                return try {
                    Record(
                        salt = Base64.getDecoder().decode(parts[0]),
                        hash = Base64.getDecoder().decode(parts[1]),
                    )
                } catch (_: Exception) {
                    null
                }
            }
        }
    }

    /** Constant-time compare so a guess cannot be timed digit by digit. */
    fun equal(a: ByteArray, b: ByteArray): Boolean {
        if (a.size != b.size) return false
        var acc = 0
        for (i in a.indices) acc = acc or (a[i].toInt() xor b[i].toInt())
        return acc == 0
    }
}

interface PINStore {
    fun read(): CaregiverPIN.Record?
    fun write(record: CaregiverPIN.Record)
    fun delete()
}

class MemoryPINStore : PINStore {
    private var record: CaregiverPIN.Record? = null
    override fun read(): CaregiverPIN.Record? = record
    override fun write(record: CaregiverPIN.Record) { this.record = record }
    override fun delete() { record = null }
}

class FilePINStore(private val file: File) : PINStore {
    override fun read(): CaregiverPIN.Record? {
        if (!file.isFile) return null
        return CaregiverPIN.Record.decode(file.readText())
    }

    override fun write(record: CaregiverPIN.Record) {
        file.parentFile?.mkdirs()
        file.writeText(record.encode())
    }

    override fun delete() {
        if (file.exists()) file.delete()
    }
}

enum class CaregiverPINResult {
    ACCEPTED,
    REJECTED,
    LOCKED_OUT,
    INVALID,
}

enum class CaregiverUnlockResult {
    UNLOCKED,
    NEEDS_PIN,
    LOCKED_OUT,
}
