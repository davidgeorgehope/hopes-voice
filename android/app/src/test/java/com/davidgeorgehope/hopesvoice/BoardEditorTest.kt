package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.BoardEditor
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardOverlayApplier
import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.BoardPayloadItem
import com.davidgeorgehope.hopesvoice.data.BoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardResponse
import com.davidgeorgehope.hopesvoice.data.ButtonFollowUp
import com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.TouchSettings
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.nio.file.Files

class MemoryBoardRepository(
    private val boards: Map<String, BoardResponse>,
) : BoardRepository {
    override suspend fun fetchBoard(folderId: String?): BoardResponse {
        return boards[folderId ?: ""] ?: throw IOException("No board for ${folderId ?: "root"}")
    }
}

object EditFixtures {
    private fun word(word: String, slug: String, folderId: String? = null) = BoardPayloadItem(
        kind = com.davidgeorgehope.hopesvoice.data.BoardItemKind.WORD,
        slug = slug,
        word = word,
        imageUrl = "",
        audioUrl = "",
        folderId = folderId,
        children = null,
        name = null,
        createdAt = null,
    )

    private fun folder(name: String, slug: String, parent: String? = null, children: List<String> = emptyList()) =
        BoardPayloadItem(
            kind = com.davidgeorgehope.hopesvoice.data.BoardItemKind.FOLDER,
            slug = slug,
            word = name,
            imageUrl = "/system/folder.png",
            audioUrl = null,
            folderId = parent,
            children = children,
            name = name,
            createdAt = null,
        )

    val root = BoardResponse(
        items = listOf(
            folder("Food", "food", children = listOf("ice-cream", "drinks")),
            word("want", "want"),
        ),
        folderId = null,
        count = 2,
    )
    val food = BoardResponse(
        items = listOf(
            folder("Drinks", "drinks", parent = "food", children = listOf("juice")),
            word("ice cream", "ice-cream", folderId = "food"),
        ),
        folderId = "food",
        count = 2,
    )
    val drinks = BoardResponse(
        items = listOf(word("juice", "juice", folderId = "drinks")),
        folderId = "drinks",
        count = 1,
    )

    fun repository(): MemoryBoardRepository = MemoryBoardRepository(
        mapOf("" to root, "food" to food, "drinks" to drinks),
    )
}

class BoardEditorTest {
    private fun editor() = BoardEditor(MemoryBoardOverlayStore())

    @Test
    fun addRenameReorderHideAndDeleteStayLocal() {
        val editor = editor()
        val banana = editor.addWord("Banana", folderId = "food")
        assertNotNull(banana)
        assertTrue(banana!!.slug.startsWith("local-"))
        assertEquals("Banana", banana.word)

        val snacks = editor.addFolder("Snacks", parentId = null)
        assertNotNull(snacks)
        assertEquals("Snacks", snacks!!.name)

        assertTrue(editor.rename(banana.slug, "Nana"))
        assertEquals("Nana", editor.current().labelFor(banana.slug, banana.word))
        assertTrue(editor.setSpokenText(banana.slug, "ba-na-na"))
        assertEquals("ba-na-na", editor.current().spokenFor(banana.slug, "Nana"))

        val juice = "juice"
        editor.reorder("food", listOf(banana.slug, juice))
        assertTrue(editor.move(juice, "food", steps = -1, currentIds = listOf(banana.slug, juice)))
        assertEquals(listOf(juice, banana.slug), editor.current().order["food"])

        editor.hide("want")
        val home = listOf(
            BoardItem.Word(WordCard("want", "want", "")),
            BoardItem.Folder(FolderCard("food", "Food")),
            BoardItem.Folder(FolderCard(snacks.slug, "Snacks")),
        )
        val hidden = BoardOverlayApplier.applyHome(home, editor.current(), coreSlugs = setOf("want"))
        assertEquals(listOf(snacks.slug, "food"), hidden.map { it.slug }.filter { it != "want" }.let {
            // want is hidden; core filter drops it; tail is snacks + food in order (snacks added to root order)
            hidden.map { item -> item.slug }
        })
        assertFalse(hidden.any { it.slug == "want" })

        editor.unhide("want")
        assertFalse(editor.current().isRemoved("want"))

        editor.delete(banana.slug)
        assertTrue(editor.current().addedWords.none { it.slug == banana.slug })
        editor.delete("want")
        assertTrue("want" in editor.current().deleted)
        val afterDelete = BoardOverlayApplier.applyHome(
            listOf(BoardItem.Word(WordCard("want", "want", "")), BoardItem.Folder(FolderCard("food", "Food"))),
            editor.current(),
            coreSlugs = setOf("want"),
        )
        assertTrue(afterDelete.none { it.slug == "want" })
    }

    @Test
    fun overlaysSurviveReloadAndARefetch() {
        val file = Files.createTempDirectory("hv-ov-").toFile().resolve("overlays.json")
        val store = FileBoardOverlayStore(file)
        val editor = BoardEditor(store)
        val added = editor.addWord("hello", folderId = null)!!
        editor.rename("food", "Meals")
        editor.setFollowUp("want", ButtonFollowUp(after = AfterWord.HOME, onHold = AfterWord.BACK))
        val again = FileBoardOverlayStore(file).read()
        assertEquals("Meals", again.labelFor("food", "Food"))
        assertEquals(added.slug, again.addedWords.single().slug)
        assertEquals(AfterWord.HOME, again.followUp("want").after)
        assertEquals(AfterWord.BACK, again.followUp("want").onHold)
    }

    @Test
    fun addedButtonsShowOnTheBoardWithoutAServerRoundTrip() = runTest {
        val overlays = MemoryBoardOverlayStore()
        val session = BoardSession(
            repository = EditFixtures.repository(),
            speaker = RecordingSpeaker(),
            overlays = overlays,
        )
        session.loadHome()
        session.editor.addWord("hello", folderId = null)
        session.editor.addFolder("Toys", parentId = null)
        session.reloadVisibleBoard()
        assertTrue(session.state.items.any { it.displayName == "hello" })
        assertTrue(session.state.items.any { it.displayName == "Toys" && it is BoardItem.Folder })

        val food = session.state.items.first { it.slug == "food" } as BoardItem.Folder
        session.openFolder(food.folder)
        session.editor.addWord("cracker", folderId = "food")
        session.reloadVisibleBoard()
        assertTrue(session.state.items.any { it.displayName == "cracker" })
        session.goHome()
        assertTrue(session.state.items.none { it.displayName == "cracker" })
        assertTrue(session.state.items.any { it.displayName == "hello" })
    }

    @Test
    fun renameShowsOnTilesAndSpokenTextIsUsedOnTap() = runTest {
        val session = BoardSession(
            repository = EditFixtures.repository(),
            speaker = RecordingSpeaker(),
            overlays = MemoryBoardOverlayStore(),
        )
        session.loadHome()
        session.editor.rename("want", "wanna")
        session.editor.setSpokenText("want", "I wanna")
        session.reloadVisibleBoard()
        val want = session.state.items.first { it.slug == "want" } as BoardItem.Word
        assertEquals("wanna", want.displayName)
        session.tapWord(want.card)
        assertEquals("I wanna", session.state.strip.spokenSentence)
    }
}

class AfterWordAndroidTest {
    private fun session(after: AfterWord = AfterWord.STAY): BoardSession {
        val prefs = MemoryProfilePreferencesStore(
            ProfilePreferences(touch = TouchSettings(afterWord = after)),
        )
        return BoardSession(
            repository = EditFixtures.repository(),
            speaker = RecordingSpeaker(),
            preferences = prefs,
            overlays = MemoryBoardOverlayStore(),
        )
    }

    @Test
    fun settingsReturnHomeAlsoWorksOnTheDefaultBoard() = runTest {
        val session = session(AfterWord.HOME)
        session.loadHome()
        val food = session.state.items.first { it.slug == "food" } as BoardItem.Folder
        session.openFolder(food.folder)
        assertEquals("food", session.state.folderId)
        val ice = session.state.items.first { it.slug == "ice-cream" } as BoardItem.Word
        session.tapWord(ice.card)
        session.applyAfterWord("ice-cream")
        assertNull(session.state.folderId)
        assertEquals("ice cream", session.state.strip.spokenSentence)
    }

    @Test
    fun stayOverridesReturnHome() = runTest {
        val session = session(AfterWord.HOME)
        session.editor.setFollowUp("ice-cream", ButtonFollowUp(after = AfterWord.STAY))
        session.loadHome()
        session.openFolder((session.state.items.first { it.slug == "food" } as BoardItem.Folder).folder)
        session.tapWord((session.state.items.first { it.slug == "ice-cream" } as BoardItem.Word).card)
        session.applyAfterWord("ice-cream")
        assertEquals("food", session.state.folderId)
    }

    @Test
    fun folderJumpOpensThatFolder() = runTest {
        val session = session()
        session.editor.setFollowUp("want", ButtonFollowUp(after = AfterWord.folder("food")))
        session.loadHome()
        session.tapWord((session.state.items.first { it.slug == "want" } as BoardItem.Word).card)
        session.applyAfterWord("want")
        assertEquals("food", session.state.folderId)
        assertEquals("want", session.state.strip.spokenSentence)
    }

    @Test
    fun backGoesToTheParentFolder() = runTest {
        val session = session()
        session.editor.setFollowUp("juice", ButtonFollowUp(after = AfterWord.BACK))
        session.loadHome()
        session.openFolder((session.state.items.first { it.slug == "food" } as BoardItem.Folder).folder)
        session.openFolder((session.state.items.first { it.slug == "drinks" } as BoardItem.Folder).folder)
        assertEquals("drinks", session.state.folderId)
        session.tapWord((session.state.items.first { it.slug == "juice" } as BoardItem.Word).card)
        session.applyAfterWord("juice")
        assertEquals("food", session.state.folderId)
    }

    @Test
    fun settingsBackFromATopFolderGoesHome() = runTest {
        val session = session(AfterWord.BACK)
        session.loadHome()
        session.openFolder((session.state.items.first { it.slug == "food" } as BoardItem.Folder).folder)
        session.tapWord((session.state.items.first { it.slug == "ice-cream" } as BoardItem.Word).card)
        session.applyAfterWord("ice-cream")
        assertNull(session.state.folderId)
    }

    @Test
    fun followUpSurvivesReload() {
        val file = Files.createTempDirectory("hv-follow-").toFile().resolve("overlays.json")
        val store = FileBoardOverlayStore(file)
        BoardEditor(store).setFollowUp("want", ButtonFollowUp(after = AfterWord.folder("food"), onHold = AfterWord.BACK))
        val again = FileBoardOverlayStore(file).read().followUp("want")
        assertEquals(AfterWord.folder("food"), again.after)
        assertEquals(AfterWord.BACK, again.onHold)
    }
}
