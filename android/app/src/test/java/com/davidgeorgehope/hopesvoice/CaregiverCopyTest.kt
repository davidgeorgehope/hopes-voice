package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.caregiver.CaregiverCopy
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverPINResult
import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.caregiver.LegacyCacheMigration
import com.davidgeorgehope.hopesvoice.caregiver.MemoryPINStore
import com.davidgeorgehope.hopesvoice.caregiver.ProfileStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files
import java.io.File

class CaregiverCopyTest {
    @Test
    fun pinMessageStaysEmptyUntilAPinIsRequested() {
        val mode = CaregiverMode(MemoryPINStore())
        assertNull(CaregiverCopy.pinMessage(mode))
        mode.unlock()
        assertNull(CaregiverCopy.pinMessage(mode))
    }

    @Test
    fun rejectedPinMentionsRemainingTriesAndNeverRepeatsThePin() {
        val mode = CaregiverMode(MemoryPINStore())
        mode.unlock()
        mode.setPIN("2468")
        mode.lock()
        mode.unlock()
        mode.submitPIN("0000")
        val message = CaregiverCopy.pinMessage(mode)
        assertEquals("That PIN did not match. 4 tries left.", message)
        assertFalse(message!!.contains("2468"))
        assertFalse(message.contains("0000"))
        assertEquals(CaregiverPINResult.REJECTED, mode.lastPINResult)
    }

    @Test
    fun lockoutMessageDoesNotInviteABypass() {
        val mode = CaregiverMode(MemoryPINStore())
        mode.unlock()
        mode.setPIN("2468")
        mode.lock()
        mode.unlock()
        repeat(5) { mode.submitPIN("0000") }
        assertEquals("PIN is locked after too many tries.", CaregiverCopy.pinMessage(mode))
    }
}

class LegacyCacheMigrationTest {
    @Test
    fun movesSliceOneCacheIntoChild1Once() {
        val parent = Files.createTempDirectory("hv-legacy-").toFile()
        val legacy = File(parent, "hopesvoice-cache").also { it.mkdirs() }
        File(legacy, "boards.json").writeText("{\"ok\":true}")
        File(File(legacy, "assets"), "want").mkdirs()
        File(File(legacy, "assets/want"), "image.png").writeBytes("pic".toByteArray())

        val root = File(parent, "hopesvoice")
        val profiles = ProfileStore(root)
        LegacyCacheMigration.migrate(legacy, profiles)

        val child1 = profiles.directoryFor(KidProfile.CHILD1)
        assertEquals("{\"ok\":true}", File(child1, "boards.json").readText())
        assertTrue(File(child1, "assets/want/image.png").isFile)

        File(legacy, "boards.json").writeText("stale")
        LegacyCacheMigration.migrate(legacy, profiles)
        assertEquals("{\"ok\":true}", File(child1, "boards.json").readText())
    }
}
