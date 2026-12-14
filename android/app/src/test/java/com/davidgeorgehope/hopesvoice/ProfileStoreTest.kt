package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.caregiver.DeleteProfileError
import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.caregiver.ProfileStore
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardJson
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

class ProfileStoreTest {
    private fun store(): ProfileStore =
        ProfileStore(Files.createTempDirectory("hv-profiles-").toFile())

    @Test
    fun startsWithTwoGenericBuiltinProfiles() {
        val store = store()
        assertEquals(listOf("child1", "child2"), store.profiles.map { it.id })
        assertEquals("Child 1", store.displayName(KidProfile.CHILD1))
        assertEquals("Child 2", store.displayName(KidProfile.CHILD2))
        assertEquals("Child 1", store.activeName)
    }

    @Test
    fun addSwitchDuplicateAndDelete() {
        val store = store()
        val added = store.addProfile(named = "Child 3")
        assertEquals("Child 3", store.displayName(added))
        assertTrue(added.id.startsWith("p-"))
        assertTrue(store.switchTo(added))
        assertEquals(added.id, store.active.id)

        val copy = store.duplicate(added)
        assertNotNull(copy)
        assertEquals("Child 3 copy", store.displayName(copy!!))
        assertNotEquals(added.id, copy.id)

        assertNull(store.delete(copy))
        assertEquals(3, store.profiles.size)
        assertNull(store.delete(added))
        assertEquals(listOf("child1", "child2"), store.profiles.map { it.id })
        assertEquals(KidProfile.CHILD1.id, store.active.id)
    }

    @Test
    fun cannotDeleteTheLastProfile() {
        val store = store()
        assertNull(store.delete(KidProfile.CHILD2))
        assertEquals(DeleteProfileError.LAST_PROFILE, store.delete(store.active))
        assertEquals(1, store.profiles.size)
    }

    @Test
    fun boardCacheIsIsolatedPerProfileAndCopiedOnDuplicate() {
        val store = store()
        val root = BoardJson.decodeBoard(BundledFixtures.ROOT_JSON)
        val food = BoardJson.decodeBoard(BundledFixtures.FOOD_JSON)
        val child1 = AssetStore(store.directoryFor(KidProfile.CHILD1))
        child1.saveBoard(root)
        val child2 = AssetStore(store.directoryFor(KidProfile.CHILD2))
        child2.saveBoard(food)

        assertEquals(listOf("food", "want"), child1.loadBoard(null)!!.items.map { it.slug })
        assertNull(child1.loadBoard("food"))
        assertEquals(listOf("juice", "ice-cream"), child2.loadBoard("food")!!.items.map { it.slug })
        assertNull(child2.loadBoard(null))

        val copy = store.duplicate(KidProfile.CHILD1)!!
        val copied = AssetStore(store.directoryFor(copy))
        assertEquals(listOf("food", "want"), copied.loadBoard(null)!!.items.map { it.slug })
        // The source profile is unchanged, and Child 2 still has only the food folder.
        assertEquals(listOf("food", "want"), AssetStore(store.directoryFor(KidProfile.CHILD1)).loadBoard(null)!!.items.map { it.slug })
        assertNull(AssetStore(store.directoryFor(KidProfile.CHILD2)).loadBoard(null))
    }

    @Test
    fun catalogSurvivesReload() {
        val dir = Files.createTempDirectory("hv-profiles-reload-").toFile()
        val first = ProfileStore(dir)
        val added = first.addProfile(named = "Child 3")
        first.switchTo(added)
        val second = ProfileStore(dir)
        assertEquals(listOf("child1", "child2", added.id), second.profiles.map { it.id })
        assertEquals(added.id, second.active.id)
        assertEquals("Child 3", second.activeName)
    }

    @Test
    fun aRenamedBuiltinProfileKeepsItsDisplayNameAfterARelaunch() {
        val dir = Files.createTempDirectory("hv-profiles-rename-").toFile()
        ProfileStore(dir).setDisplayName("Kid A", KidProfile.CHILD1)
        val again = ProfileStore(dir)
        assertEquals("Kid A", again.displayName(KidProfile.CHILD1))
        assertEquals("Child 2", again.displayName(KidProfile.CHILD2))
    }
}
