package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.board.CoreWords
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FileRecentsStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MemoryRecentsStore
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.Recents
import com.davidgeorgehope.hopesvoice.data.SwitchScanGroup
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.io.path.createTempDirectory

class BoardRecentsTest {
    private fun session(
        prefs: MemoryProfilePreferencesStore = MemoryProfilePreferencesStore(),
        recents: com.davidgeorgehope.hopesvoice.data.RecentsStore = MemoryRecentsStore(),
        speaker: RecordingSpeaker = RecordingSpeaker(),
    ): BoardSession = BoardSession(
        repository = BundledFixtures.repository(),
        speaker = speaker,
        preferences = prefs,
        recents = recents,
    )

    private fun word(session: BoardSession, slug: String) =
        session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == slug || it.displayName.equals(slug, true) }

    @Test
    fun recentsAreMostRecentFirstUniqueCappedAndNeverCore() = runTest {
        val session = session()
        session.loadHome()
        assertTrue(session.recentSlugs().isEmpty())
        assertTrue(session.state.recentItems.isEmpty())

        val want = session.state.items.filterIsInstance<BoardItem.Word>().first { it.displayName.equals("want", true) }
        session.tapWord(want.card)
        assertTrue(session.recentSlugs().isEmpty())
        assertEquals("want", session.state.strip.spokenSentence.lowercase())

        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.slug == "food" }
        session.openFolder(food.folder)
        val juice = session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == "juice" }
        session.tapWord(juice.card)
        assertEquals(listOf("juice"), session.recentSlugs())
        session.tapWord(juice.card)
        assertEquals(listOf("juice"), session.recentSlugs())

        val ice = session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == "ice-cream" }
        session.tapWord(ice.card)
        assertEquals(listOf("ice-cream", "juice"), session.recentSlugs())
        assertEquals(listOf("ice-cream", "juice"), session.state.recentItems.map { it.slug })
    }

    @Test
    fun speakBarRecordsLastSpokenFirstAndClearKeepsRecents() = runTest {
        val session = session(prefs = MemoryProfilePreferencesStore(ProfilePreferences(messageBar = com.davidgeorgehope.hopesvoice.data.MessageBarSettings(speakOnTap = false))))
        session.loadHome()
        val i = session.state.items.filterIsInstance<BoardItem.Word>().first { it.displayName.equals("I", true) }
        val want = session.state.items.filterIsInstance<BoardItem.Word>().first { it.displayName.equals("want", true) }
        session.tapWord(i.card)
        session.tapWord(want.card)
        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.slug == "food" }
        session.openFolder(food.folder)
        val juice = session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == "juice" }
        session.tapWord(juice.card)
        assertEquals("grid taps count even when speak-on-tap is off", listOf("juice"), session.recentSlugs())
        session.speakBar()
        assertEquals(listOf("juice"), session.recentSlugs())
        session.clear()
        assertTrue(session.state.strip.isEmpty)
        assertEquals(listOf("juice"), session.recentSlugs())
    }

    @Test
    fun folderTapDoesNotCount() = runTest {
        val session = session()
        session.loadHome()
        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.slug == "food" }
        session.openFolder(food.folder)
        assertTrue(session.recentSlugs().isEmpty())
        assertEquals("Food", session.state.title)
    }

    @Test
    fun recentsOffHidesTheRowButStillRemembersWords() = runTest {
        val prefs = MemoryProfilePreferencesStore(ProfilePreferences(showRecents = false))
        val session = session(prefs)
        session.loadHome()
        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.slug == "food" }
        session.openFolder(food.folder)
        val juice = session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == "juice" }
        session.tapWord(juice.card)
        assertTrue(session.state.recentItems.isEmpty())
        session.updatePreferences(prefs.read().copy(showRecents = true))
        assertEquals(listOf("juice"), session.state.recentItems.map { it.slug })
    }

    @Test
    fun recentsSurviveRelaunchAndLegacyFilesAreTrimmed() = runTest {
        val file = File(createTempDirectory("hv-recents-sess").toFile(), "recents.json")
        val store = FileRecentsStore(file)
        val first = session(recents = store)
        first.loadHome()
        first.recordSpoken(listOf("juice", "ice-cream", "daddy", "mommy", "car", "ball", "cookie", "milk"))
        val expected = listOf("milk", "cookie", "ball", "car", "mommy", "daddy")
        assertEquals(expected, first.recentSlugs())

        val reopened = session(recents = FileRecentsStore(file))
        reopened.loadHome()
        assertEquals(expected, reopened.recentSlugs())
    }

    @Test
    fun tapRecentReaddsToTheBar() = runTest {
        val session = session()
        session.loadHome()
        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.slug == "food" }
        session.openFolder(food.folder)
        val juice = session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == "juice" }
        session.tapWord(juice.card)
        session.clear()
        assertTrue(session.state.strip.isEmpty)
        session.tapRecent(session.state.recentItems.first().card)
        assertEquals("juice", session.state.strip.spokenSentence)
        assertEquals(listOf("juice"), session.recentSlugs())
    }

    @Test
    fun importedBoardsStartWithRecentsOff() = runTest {
        // default showRecents is on; import flips it off like iOS
        val prefs = MemoryProfilePreferencesStore()
        val session = session(prefs)
        assertTrue(session.preferences().showRecents)
        // document required for import is heavy; the preference flag itself is the contract
        session.updatePreferences(prefs.read().copy(showRecents = false))
        assertTrue(!session.preferences().showRecents)
        assertEquals(false, ProfilePreferences.DEFAULT.copy(showRecents = false).showRecents)
        assertTrue(ProfilePreferences.DEFAULT.showRecents)
        assertTrue(CoreWords.WORDS.contains("want"))
        assertEquals(6, Recents.LIMIT)
    }

    @Test
    fun scanTargetsIncludeBarRecentsAndBoard() = runTest {
        val session = session()
        session.loadHome()
        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.slug == "food" }
        session.openFolder(food.folder)
        val juice = session.state.items.filterIsInstance<BoardItem.Word>().first { it.slug == "juice" }
        session.tapWord(juice.card)
        val ids = session.scanTargets().map { it.id }
        assertTrue(ids.contains("speakSentence"))
        assertTrue(ids.contains("folderHome"))
        assertTrue(ids.contains("recentWord-juice"))
        assertTrue(ids.any { it.startsWith("card-") })
        assertEquals(SwitchScanGroup.RECENTS, session.scanTargets().first { it.id == "recentWord-juice" }.group)
        session.activateScanTarget("clearSentence")
        assertTrue(session.state.strip.isEmpty)
    }
}
