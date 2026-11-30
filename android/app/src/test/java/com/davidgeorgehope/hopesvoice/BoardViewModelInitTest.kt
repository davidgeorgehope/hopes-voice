package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.board.BoardViewModel
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode
import com.davidgeorgehope.hopesvoice.caregiver.MemoryPINStore
import com.davidgeorgehope.hopesvoice.caregiver.ProfileStore
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.SyncStatus
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Test
import java.nio.file.Files

@OptIn(ExperimentalCoroutinesApi::class)
class BoardViewModelInitTest {
    private val dispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun constructingTheViewModelPublishesInitialStateWithoutCrashing() {
        val root = Files.createTempDirectory("hv-vm-init").toFile()
        root.deleteOnExit()
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = RecordingSpeaker(),
        )
        val model = BoardViewModel(
            session = session,
            caregiver = CaregiverMode(MemoryPINStore()),
            profiles = ProfileStore(root),
            rebuild = { error("rebuild should not run during construction") },
        )
        val state = model.state.value
        assertEquals(SyncStatus.OFF.text(), state.syncStatus)
        assertEquals("Child 1", state.activeProfileName)
        assertFalse(state.showSettings)
        assertFalse(state.isEditing)
        assertFalse(state.showProfiles)
        assertFalse(state.hasSyncToken)
        assertEquals(0, state.syncVersion)
    }
}
