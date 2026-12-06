package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.InstallIdentity
import com.davidgeorgehope.hopesvoice.data.MemoryImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.StarterPack
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * A brand-new install shows the same bundled starter words and pictures as iOS, offline (#162).
 * The Android copy of the pack must be byte-identical to ios/BestWishes/BestWishes/StarterPack.
 */
class StarterPackTest {
    private val androidPack = File("src/main/assets/starter")
    private val iosPack = File("../../ios/BestWishes/BestWishes/StarterPack")
    private val open: (String) -> java.io.InputStream? = { name -> File(androidPack, name).takeIf { it.isFile }?.inputStream() }

    @Test
    fun androidPackMatchesTheIosStarterPack() {
        assertTrue("iOS pack not found at ${iosPack.absolutePath}", iosPack.isDirectory)
        val iosFiles = iosPack.listFiles()!!.filter { it.name.endsWith(".png") || it.name == StarterPack.BOARD_FILE }.map { it.name }.sorted()
        val androidFiles = androidPack.listFiles()!!.map { it.name }.sorted()
        assertEquals(iosFiles, androidFiles)
        for (name in iosFiles) {
            assertTrue("$name differs from iOS", File(iosPack, name).readBytes().contentEquals(File(androidPack, name).readBytes()))
        }
    }

    private fun offlineSession(dir: File): BoardSession {
        val store = AssetStore(dir)
        val repo = FallbackBoardRepository(ApiBoardRepository(baseUrl = "http://127.0.0.1:1"), BundledFixtures.repository(), store)
        return BoardSession(repository = repo, speaker = RecordingSpeaker(), assetStore = store)
    }

    @Test
    fun newInstallOfflineOpensTheStarterWordsWithPictures() = runTest {
        val dir = Files.createTempDirectory("hv-starter-").toFile()
        val store = AssetStore(dir)
        assertTrue(StarterPack.seedIfNew(InstallIdentity("a".repeat(20), InstallIdentity.Seed.STARTER), store, MemoryImportedBoardStore(), open))
        val session = offlineSession(dir)
        session.loadHome()
        assertEquals(BoardSource.CACHE, session.state.source)
        val words = session.state.items.filterIsInstance<BoardItem.Word>()
        assertEquals(36, words.size)
        assertEquals(listOf("I", "you", "want", "more", "go", "stop"), words.take(6).map { it.card.word })
        for (w in words) assertTrue("${w.card.word} has no bundled picture", store.hasImage(w.slug))
        assertFalse("starter words are real buttons, not letter placeholders", words.any { it.slug.startsWith("core:") })
    }

    @Test
    fun anInstallThatAlreadyHasABoardIsNotReseeded() {
        val dir = Files.createTempDirectory("hv-starter-").toFile()
        val store = AssetStore(dir)
        store.saveBoard(com.davidgeorgehope.hopesvoice.data.BoardJson.decodeBoard(BundledFixtures.ROOT_JSON))
        assertFalse(StarterPack.seedIfNew(InstallIdentity("a".repeat(20), InstallIdentity.Seed.STARTER), store, MemoryImportedBoardStore(), open))
        assertFalse(StarterPack.seedIfNew(InstallIdentity("a".repeat(20), InstallIdentity.Seed.LEGACY), AssetStore(Files.createTempDirectory("hv-l-").toFile()), MemoryImportedBoardStore(), open))
    }
}
