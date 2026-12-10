package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardItemKind
import com.davidgeorgehope.hopesvoice.data.BoardPayloadItem
import com.davidgeorgehope.hopesvoice.data.BoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardResponse
import com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MemorySyncStore
import com.davidgeorgehope.hopesvoice.data.NotReadyStyle
import com.davidgeorgehope.hopesvoice.data.StarterBoard
import com.davidgeorgehope.hopesvoice.data.StarterVocab
import com.davidgeorgehope.hopesvoice.data.SyncState
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * Starter presets (#172): A few words / Core words / Core words and folders, coming-soon or empty seats, and
 * "Show a few more words", as iOS StarterVocabTests. The shared cases are tests/shared/cases/starter-presets.json.
 */
class StarterPresetsTest {
    private val shared = Json.parseToJsonElement(File("../../tests/shared/cases/starter-presets.json").readText()).jsonObject
    private val folderNames = shared["folders"]!!.jsonArray.map { it.jsonPrimitive.content }

    private class Board(val folders: List<String>) : BoardRepository {
        override suspend fun fetchBoard(folderId: String?): BoardResponse {
            val items = if (folderId == null) {
                folders.map { name ->
                    BoardPayloadItem(BoardItemKind.FOLDER, name.lowercase(), name, "", null, null, emptyList(), name, null)
                }
            } else {
                listOf(BoardPayloadItem(BoardItemKind.WORD, "car", "car", "", null, folderId, null, null, null))
            }
            return BoardResponse(items = items, folderId = folderId, count = items.size)
        }
    }

    private fun session(
        overlays: com.davidgeorgehope.hopesvoice.data.BoardOverlayStore = MemoryBoardOverlayStore(),
        prefs: com.davidgeorgehope.hopesvoice.data.ProfilePreferencesStore = MemoryProfilePreferencesStore(),
        speaker: RecordingSpeaker = RecordingSpeaker(),
    ) = BoardSession(repository = Board(folderNames), speaker = speaker, preferences = prefs, overlays = overlays)

    private fun label(item: BoardItem): String = when (item) {
        is BoardItem.Word -> item.card.word
        is BoardItem.Folder -> item.folder.name
    }

    /** What the child sees on Home, by label: usable, dimmed coming soon, or gone (an empty spot). */
    private data class Home(val shown: List<String>, val comingSoon: List<String>, val hidden: List<String>)

    private suspend fun home(s: BoardSession): Home {
        s.setEditing(true)
        s.loadHome()
        val all = s.state.items
        s.setEditing(false)
        s.loadHome()
        val visible = s.state.items.map { it.slug }.toSet()
        val soon = all.filter { s.isComingSoon(it) && it.slug in visible }
        val hidden = all.filter { it.slug !in visible }
        val shown = all.filter { it.slug in visible && !s.isComingSoon(it) }
        return Home(shown.map(::label), soon.map(::label), hidden.map(::label))
    }

    @Test
    fun sharedStarterPresetCases() = runTest {
        val cases = shared["cases"]!!.jsonArray
        assertTrue(cases.size >= 6)
        for (raw in cases) {
            val c = raw.jsonObject
            val id = c["id"]!!.jsonPrimitive.content
            val s = session()
            s.loadHome()
            for (step in c["steps"]!!.jsonArray.map { it.jsonObject }) {
                step["apply"]?.let { board ->
                    s.applyStarterBoard(StarterBoard.decode(board.jsonPrimitive.content)!!, NotReadyStyle.decode(step["style"]!!.jsonPrimitive.content)!!)
                }
                step["showMore"]?.let { want -> assertEquals("$id showMore", want.jsonPrimitive.boolean, s.showAFewMoreWords()) }
            }
            val expect = c["expect"]!!.jsonObject
            val h = home(s)
            assertEquals("$id shown", expect["shown"]!!.jsonPrimitive.int, h.shown.size)
            assertEquals("$id comingSoon", expect["comingSoon"]!!.jsonPrimitive.int, h.comingSoon.size)
            assertEquals("$id hidden", expect["hidden"]!!.jsonPrimitive.int, h.hidden.size)
            assertEquals("$id preset", expect["preset"]!!.jsonPrimitive.content, s.state.starterBoard?.raw ?: StarterBoard.CORE_AND_FOLDERS.raw)
            assertEquals("$id canShowMore", expect["canShowMore"]!!.jsonPrimitive.boolean, s.state.canShowMoreWords)
            expect["shownFirst"]?.jsonArray?.map { it.jsonPrimitive.content }?.let { assertEquals("$id shownFirst", it, h.shown.take(it.size)) }
            expect["comingSoonIncludes"]?.jsonArray?.forEach { assertTrue("$id $it coming soon", it.jsonPrimitive.content in h.comingSoon) }
            expect["hiddenIncludes"]?.jsonArray?.forEach { assertTrue("$id $it hidden", it.jsonPrimitive.content in h.hidden) }
            expect["tapDoesNothing"]?.jsonArray?.forEach { el ->
                val item = s.state.items.first { label(it) == el.jsonPrimitive.content }
                s.tap(item)
                assertTrue("$id tapping $el adds nothing", s.state.strip.chips.isEmpty())
            }
        }
    }

    @Test
    fun groupsMatchIos() {
        assertEquals(listOf(12, 24, 36, 38), StarterVocab.groupEnds(38))
        assertEquals(24, StarterVocab.nextGroupEnd(12, 38))
        assertEquals(null, StarterVocab.nextGroupEnd(38, 38))
        assertEquals(StarterBoard.A_FEW_WORDS, StarterVocab.board(12, 38))
        assertEquals(StarterBoard.CORE_WORDS, StarterVocab.board(36, 38))
        assertEquals(StarterBoard.CORE_AND_FOLDERS, StarterVocab.board(38, 38))
    }

    @Test
    fun aShownWordStillSpeaksAndAComingSoonOneDoesNot() = runTest {
        val speaker = RecordingSpeaker()
        val s = session(speaker = speaker)
        s.loadHome()
        s.applyStarterBoard(StarterBoard.A_FEW_WORDS, NotReadyStyle.COMING_SOON)
        val my = s.state.items.first { label(it) == "my" }
        assertTrue(s.isComingSoon(my))
        s.tap(my)
        assertTrue(speaker.spoken.isEmpty())
        s.tap(s.state.items.first { label(it) == "want" })
        assertEquals(listOf("want"), s.state.strip.chips.map { it.spokenText })
        assertEquals(listOf("want"), speaker.spoken)
    }

    @Test
    fun presetSurvivesAReloadAndSyncCarriesComingSoon() = runTest {
        val dir = Files.createTempDirectory("hv-starter-presets-").toFile()
        val overlays = FileBoardOverlayStore(File(dir, "overlays.json"))
        val prefs = FileProfilePreferencesStore(File(dir, "preferences.json"))
        val first = session(overlays = overlays, prefs = prefs)
        first.loadHome()
        first.applyStarterBoard(StarterBoard.A_FEW_WORDS, NotReadyStyle.COMING_SOON)
        assertTrue(first.showAFewMoreWords())

        val reloaded = session(
            overlays = FileBoardOverlayStore(File(dir, "overlays.json")),
            prefs = FileProfilePreferencesStore(File(dir, "preferences.json")),
        )
        reloaded.loadHome()
        assertEquals(StarterBoard.CORE_WORDS, reloaded.state.starterBoard)
        assertEquals(NotReadyStyle.COMING_SOON, reloaded.state.notReadyStyle)
        assertEquals(first.state.comingSoon, reloaded.state.comingSoon)
        assertTrue("folder:toys" in reloaded.state.comingSoon)
        assertTrue(reloaded.state.canShowMoreWords)

        // Sync sends the coming-soon seats with iOS ids, and a remote change lands in the overlays.
        val sync = MemorySyncStore()
        sync.overlays = overlays.read()
        val (doc, _) = sync.snapshot(SyncState())
        assertEquals(overlays.read().comingSoon.sorted(), doc.overlays.comingSoon)
        sync.applyOverlays(doc.overlays.copy(comingSoon = listOf("core:my")))
        assertEquals(setOf("core:my"), sync.overlays.comingSoon)
    }

    @Test
    fun anImportedBoardIgnoresPresets() = runTest {
        val imported = com.davidgeorgehope.hopesvoice.data.MemoryImportedBoardStore()
        imported.write(com.davidgeorgehope.hopesvoice.data.BoardImport.decode(File("../../tests/shared/fixtures/folders.bestwishes.json").readText()))
        val s = BoardSession(repository = Board(folderNames), speaker = RecordingSpeaker(), imported = imported)
        s.loadHome()
        s.applyStarterBoard(StarterBoard.A_FEW_WORDS, NotReadyStyle.COMING_SOON)
        assertFalse(s.showAFewMoreWords())
        assertTrue(s.state.comingSoon.isEmpty())
        assertFalse(s.state.canShowMoreWords)
    }
}
