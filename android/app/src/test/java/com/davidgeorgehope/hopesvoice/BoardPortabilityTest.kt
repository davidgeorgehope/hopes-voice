package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BOARD_IMPORT_FORMAT
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BoardImportException
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.ButtonContentMode
import com.davidgeorgehope.hopesvoice.data.ColorMode
import com.davidgeorgehope.hopesvoice.data.ColorSettings
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.FolderShareIO
import com.davidgeorgehope.hopesvoice.data.ImportedBoard
import com.davidgeorgehope.hopesvoice.data.MemoryImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.SearchGuideStep
import com.davidgeorgehope.hopesvoice.data.ShareCard
import com.davidgeorgehope.hopesvoice.data.ShareFolder
import com.davidgeorgehope.hopesvoice.speech.Speaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

private class SilentSpeaker : Speaker {
    override fun speak(text: String, volume: Float, flush: Boolean) {}
    override fun stop() {}
}

class BoardPortabilityTest {
    private fun sample(): String =
        javaClass.classLoader!!.getResource("sample.board.json")!!.readText()

    private fun session(imported: MemoryImportedBoardStore = MemoryImportedBoardStore()): BoardSession =
        BoardSession(
            repository = BundledFixtures.repository(),
            speaker = SilentSpeaker(),
            imported = imported,
        )

    @Test
    fun importReplacesTheBoardAndKeepsEmptyCellsForMotorMemory() = runTest {
        val imported = MemoryImportedBoardStore()
        val session = session(imported)
        session.importBoard(BoardImport.decodeAndValidate(sample()))
        session.loadHome()
        assertEquals(BoardSource.IMPORTED, session.state.source)
        assertTrue(session.state.usesImportedBoard)
        assertEquals(6, session.state.gridCols)
        assertEquals(6, session.state.gridRows)
        assertEquals(36, session.state.slots.size)
        assertEquals(4, session.state.items.size)
        val want = session.state.slots.first { it.item?.displayName == "I want" }
        assertEquals(0, want.row)
        assertEquals(0, want.col)
        val things = session.state.slots.first { it.item?.displayName == "Things" }
        assertEquals(1, things.row)
        assertEquals(2, things.col)
        assertTrue(session.state.slots.any { it.row == 2 && it.col == 0 && it.item == null })
        session.tap(want.item!!)
        assertEquals("I want", session.state.strip.spokenSentence)
        session.openFolder((want.item as BoardItem.Folder).folder)
        assertEquals("food", session.state.folderId)
        assertEquals(listOf("water"), session.state.items.map { it.slug })
        assertEquals(0, session.state.slots.first { it.item != null }.row)
        assertEquals(1, session.state.slots.first { it.item != null }.col)
    }

    @Test
    fun importedActionClearEmptiesTheMessageBar() = runTest {
        val session = session()
        session.importBoard(BoardImport.decodeAndValidate(sample()))
        session.loadHome()
        val help = session.state.items.first { it.slug == "help" } as BoardItem.Word
        session.tapWord(help.card)
        assertEquals("help", session.state.strip.spokenSentence)
        val clear = session.state.items.first { it.slug == "clear" }
        assertEquals("clear", session.actionFor(clear.slug))
        session.tap(clear)
        assertTrue(session.state.strip.isEmpty)
    }

    @Test
    fun invalidImportIsRejectedAndThePreviousBoardStays() = runTest {
        val imported = MemoryImportedBoardStore()
        val session = session(imported)
        session.importBoard(BoardImport.decodeAndValidate(sample()))
        session.loadHome()
        try {
            session.importBoard(BoardImport.decode(sample().replace(BOARD_IMPORT_FORMAT, "nope")))
            throw AssertionError("expected reject")
        } catch (_: BoardImportException) { }
        assertEquals("home", imported.read()!!.profile.homeBoard)
        session.loadHome()
        assertEquals(BoardSource.IMPORTED, session.state.source)
        assertTrue(session.state.items.any { it.displayName == "I want" })
    }

    @Test
    fun removingTheImportRestoresTheFixtureBoard() = runTest {
        val session = session()
        session.loadHome()
        assertEquals(BoardSource.FIXTURE, session.state.source)
        val fixtureFirst = session.state.items.first().displayName
        session.importBoard(BoardImport.decodeAndValidate(sample()))
        session.loadHome()
        assertEquals(BoardSource.IMPORTED, session.state.source)
        session.clearImport()
        session.loadHome()
        assertEquals(BoardSource.FIXTURE, session.state.source)
        assertEquals(fixtureFirst, session.state.items.first().displayName)
        assertFalse(session.state.usesImportedBoard)
        assertTrue(session.state.slots.isEmpty())
    }

    @Test
    fun exportOfAnImportedBoardRoundTripsAndExportOfTheDefaultBoardIsValid() = runTest {
        val session = session()
        session.importBoard(BoardImport.decodeAndValidate(sample()))
        val again = BoardImport.decodeAndValidate(BoardImport.encode(session.exportBoard()))
        assertEquals("home", again.profile.homeBoard)
        assertEquals(listOf("home", "food"), again.boards.map { it.id })

        session.clearImport()
        session.loadHome()
        val food = session.state.items.filterIsInstance<BoardItem.Folder>().first()
        session.openFolder(food.folder)
        session.goHome()
        val exported = session.exportBoard()
        assertEquals(BOARD_IMPORT_FORMAT, exported.format)
        assertTrue(BoardImport.validate(exported).isValid)
        assertTrue(exported.boards.any { it.id == "home" })
        assertTrue(exported.boards.any { board -> board.cells.any { it.id == food.slug || it.target == food.slug } })
    }

    @Test
    fun folderShareIsAdditiveAndASecondImportIsASecondCopy() = runTest {
        val session = session()
        session.loadHome()
        val share = FolderShareIO.make(
            folderName = "Picnic",
            folders = listOf(ShareFolder(id = "picnic", name = "Picnic", memberSlugs = listOf("sandwich"))),
            cards = listOf(ShareCard(word = "sandwich", slug = "sandwich")),
        )
        session.importFolderShare(share)
        session.loadHome()
        val first = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.displayName == "Picnic" }
        session.importFolderShare(share)
        session.loadHome()
        val picnic = session.state.items.filterIsInstance<BoardItem.Folder>().filter { it.displayName == "Picnic" }
        assertEquals(2, picnic.size)
        assertNotEquals(picnic[0].slug, picnic[1].slug)
        session.openFolder(first.folder)
        assertTrue(session.state.items.any { it.displayName == "sandwich" })
    }

    @Test
    fun sidecarFilePicturesAreCopiedAndGenerateSourcesAreIgnored() {
        val dir = Files.createTempDirectory("hv-side-").toFile()
        val picture = dir.resolve("help.png")
        picture.writeBytes(byteArrayOf(10, 20, 30, 40))
        val json = """
            {"format":"$BOARD_IMPORT_FORMAT","profile":{"homeBoard":"home","grid":{"rows":1,"cols":2}},
             "boards":[{"id":"home","title":"Home","cells":[
                {"id":"help","row":0,"col":0,"type":"word","label":"help","image":{"source":"file","path":"help.png"}},
                {"id":"want","row":0,"col":1,"type":"word","label":"want","image":{"source":"generate","prompt":"want"}}
             ]}]}
        """.trimIndent()
        val document = BoardImport.decodeAndValidate(json)
        val store = AssetStore(dir.resolve("cache"))
        val copied = ImportedBoard.copySidecarImages(document, dir, store)
        assertEquals(1, copied)
        assertTrue(store.hasImage("help"))
        assertFalse(store.hasImage("want"))
    }

    @Test
    fun picturesNextToTheImportFileComeInLikeOnIos() {
        // A board folder: board.json, images/<photo> for file cells, generated/<cell id>.png for generate cells.
        val dir = Files.createTempDirectory("hv-bundle-").toFile()
        dir.resolve("images").mkdirs(); dir.resolve("generated").mkdirs()
        dir.resolve("images/photo-1.jpg").writeBytes(byteArrayOf(1, 2, 3))
        dir.resolve("generated/want.png").writeBytes(byteArrayOf(4, 5, 6))
        dir.resolve("generated/folder-snacks.png").writeBytes(byteArrayOf(7, 8, 9))
        val json = """
            {"format":"$BOARD_IMPORT_FORMAT","profile":{"homeBoard":"home","grid":{"rows":1,"cols":4}},
             "boards":[{"id":"home","title":"Home","cells":[
                {"id":"dog","row":0,"col":0,"type":"word","label":"dog","image":{"source":"file","path":"images/photo-1.jpg"}},
                {"id":"want","row":0,"col":1,"type":"word","label":"want","image":{"source":"generate","prompt":"want"}},
                {"id":"folder-snacks","row":0,"col":2,"type":"folder","label":"snacks","target":"snacks","image":{"source":"generate","prompt":"snacks"}},
                {"id":"more","row":0,"col":3,"type":"word","label":"more","image":{"source":"generate","prompt":"more"}}
             ]},{"id":"snacks","title":"Snacks","cells":[]}]}
        """.trimIndent()
        val document = BoardImport.decodeAndValidate(json)
        val store = AssetStore(dir.resolve("cache"))
        assertEquals(3, ImportedBoard.copySidecarImages(document, dir, store))
        assertTrue(store.hasImage("dog"))
        assertTrue(store.hasImage("want"))
        assertTrue(store.hasImage("folder-snacks"))
        assertFalse(store.hasImage("more"))
    }

    @Test
    fun generatedPicturesMayUseAFileSafeNameForCellIdsWithColons() {
        // Android shared storage refuses ':' in file names, so a board folder copied to a device has home_0_1.png.
        val dir = Files.createTempDirectory("hv-safe-").toFile()
        dir.resolve("generated").mkdirs()
        dir.resolve("generated/home_0_1.png").writeBytes(byteArrayOf(1, 2))
        val json = """
            {"format":"$BOARD_IMPORT_FORMAT","profile":{"homeBoard":"home","grid":{"rows":1,"cols":1}},
             "boards":[{"id":"home","title":"Home","cells":[
                {"id":"home:0:1","row":0,"col":0,"type":"word","label":"go","image":{"source":"generate","prompt":"go"}}
             ]}]}
        """.trimIndent()
        val store = AssetStore(dir.resolve("cache"))
        assertEquals(1, ImportedBoard.copySidecarImages(BoardImport.decodeAndValidate(json), dir, store))
        assertTrue(store.hasImage("home:0:1"))
        assertEquals("home_0_1", ImportedBoard.fileSafeName("home:0:1"))
    }

    @Test
    fun aBoardFolderPicksItsBoardFile() {
        assertEquals("b.bestwishes.json", com.davidgeorgehope.hopesvoice.data.BoardFolderImport.pickBoardFile(listOf("a.json", "b.bestwishes.json", "x.png")))
        assertEquals("a.json", com.davidgeorgehope.hopesvoice.data.BoardFolderImport.pickBoardFile(listOf("a.json", "x.png")))
        assertNull(com.davidgeorgehope.hopesvoice.data.BoardFolderImport.pickBoardFile(listOf("a.json", "c.json")))
        assertNull(com.davidgeorgehope.hopesvoice.data.BoardFolderImport.pickBoardFile(listOf("x.png")))
    }

    @Test
    fun guidedSearchHighlightsThePathToAWord() = runTest {
        val session = session()
        session.importBoard(BoardImport.decodeAndValidate(sample()))
        session.loadHome()
        val hits = session.search("water")
        assertEquals(1, hits.size)
        assertEquals("Home › Food", hits[0].pathText)
        session.startGuide(hits[0])
        assertEquals("folder:food", session.state.highlightId)
        val want = session.state.items.filterIsInstance<BoardItem.Folder>().first { it.folder.targetId == "food" }
        session.openFolder(want.folder)
        assertEquals("water", session.state.highlightId)
        session.tapWord((session.state.items.first { it.slug == "water" } as BoardItem.Word).card)
        assertNull(session.state.searchGuide)
        assertNull(session.state.highlightId)
    }

    @Test
    fun fitzgeraldBorderColorsApplyOnTheDefaultBoard() = runTest {
        val session = session()
        session.loadHome()
        assertEquals(ColorMode.BORDER, session.state.colors.mode)
        assertTrue(session.state.colors.usesFitzgerald)
        val want = session.state.styles["want"] ?: session.state.styles.entries.first { it.key.contains("want") || it.value.borderHex == "93C47D" }.value
        // core word "want" (or "I want") should get the verb rim
        val verb = session.state.items.first { it.displayName.equals("want", true) || it.displayName.startsWith("I want") }
        assertEquals("93C47D", session.state.styles.getValue(verb.slug).borderHex)
        assertEquals("FFFFFF", session.state.styles.getValue(verb.slug).backgroundHex)
    }

    @Test
    fun preferencesRoundTripColorsDisplayAndSearch() {
        val file = Files.createTempDirectory("hv-prefs-").toFile().resolve("preferences.json")
        val store = FileProfilePreferencesStore(file)
        val value = ProfilePreferences(
            colors = ColorSettings(scheme = "fitzgerald", mode = ColorMode.FILL),
            display = com.davidgeorgehope.hopesvoice.data.ButtonDisplay(
                content = ButtonContentMode.WORD_ONLY,
                wordAbovePicture = true,
                textSize = com.davidgeorgehope.hopesvoice.data.ButtonTextSize.LARGE,
            ),
            childCanSearch = true,
            recentSearches = listOf("water", "help"),
        )
        store.write(value)
        val read = store.read()
        assertEquals(ColorMode.FILL, read.colors.mode)
        assertEquals(ButtonContentMode.WORD_ONLY, read.display.content)
        assertTrue(read.display.wordAbovePicture)
        assertEquals(com.davidgeorgehope.hopesvoice.data.ButtonTextSize.LARGE, read.display.textSize)
        assertTrue(read.childCanSearch)
        assertEquals(listOf("water", "help"), read.recentSearches)
        // old files without the new keys keep the PECS border default
        file.writeText("""{"speakOnTap":true,"speakOnBarTap":true,"clearAfterSpeak":false,"keepMessageHistory":true}""")
        val old = FileProfilePreferencesStore(file).read()
        assertEquals(ColorMode.BORDER, old.colors.mode)
        assertTrue(old.colors.usesFitzgerald)
        assertFalse(old.childCanSearch)
        assertEquals(ButtonContentMode.PICTURE_AND_WORD, old.display.content)
    }
}
