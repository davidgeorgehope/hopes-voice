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
 * A brand-new install shows the same bundled starter words, pictures (#162) and voice clips (#172) as iOS, offline.
 * The Android copy of the pack must be byte-identical to ios/BestWishes/BestWishes/StarterPack.
 */
class StarterPackTest {
    private val androidPack = File("src/main/assets/starter")
    private val iosPack = File("../../ios/BestWishes/BestWishes/StarterPack")
    private val open: (String) -> java.io.InputStream? = { name -> File(androidPack, name).takeIf { it.isFile }?.inputStream() }

    @Test
    fun androidPackMatchesTheIosStarterPack() {
        assertTrue("iOS pack not found at ${iosPack.absolutePath}", iosPack.isDirectory)
        val iosFiles = iosPack.listFiles()!!.filter { it.name.endsWith(".png") || it.name.endsWith(".mp3") || it.name == StarterPack.BOARD_FILE }.map { it.name }.sorted()
        assertEquals("36 pictures, 36 voice clips and the board", 73, iosFiles.size)
        val androidFiles = androidPack.listFiles()!!.map { it.name }.sorted()
        assertEquals(iosFiles, androidFiles)
        for (name in iosFiles) {
            assertTrue("$name differs from iOS", File(iosPack, name).readBytes().contentEquals(File(androidPack, name).readBytes()))
        }
    }

    private fun offlineSession(
        dir: File,
        speaker: RecordingSpeaker = RecordingSpeaker(),
        prefs: com.davidgeorgehope.hopesvoice.data.ProfilePreferencesStore = com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore(),
        overlays: com.davidgeorgehope.hopesvoice.data.BoardOverlayStore = com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore(),
        voices: com.davidgeorgehope.hopesvoice.data.VoiceStore = com.davidgeorgehope.hopesvoice.data.MemoryVoiceStore(),
    ): BoardSession {
        val store = AssetStore(dir)
        val repo = FallbackBoardRepository(ApiBoardRepository(baseUrl = "http://127.0.0.1:1"), BundledFixtures.repository(), store)
        return BoardSession(repository = repo, speaker = speaker, assetStore = store, preferences = prefs, overlays = overlays, voices = voices)
    }

    private fun seeded(): File {
        val dir = Files.createTempDirectory("hv-starter-").toFile()
        assertTrue(StarterPack.seedIfNew(InstallIdentity("a".repeat(20), InstallIdentity.Seed.STARTER), AssetStore(dir), MemoryImportedBoardStore(), open))
        return dir
    }

    private fun word(session: BoardSession, label: String): BoardItem.Word =
        session.state.items.filterIsInstance<BoardItem.Word>().first { it.card.word == label }

    @Test
    fun newInstallHasEveryStarterVoiceClip() {
        val dir = seeded()
        val store = AssetStore(dir)
        val board = com.davidgeorgehope.hopesvoice.data.BoardJson.decodeBoard(File(androidPack, StarterPack.BOARD_FILE).readText())
        for (item in board.items) {
            assertTrue("${item.slug} has no bundled voice clip", store.hasAudio(item.slug))
            assertTrue(store.readAudio(item.slug)!!.contentEquals(File(androidPack, "${item.slug}.mp3").readBytes()))
        }
    }

    @Test
    fun tappingAStarterWordPlaysItsVoiceClipOffline() = runTest {
        val speaker = RecordingSpeaker()
        val session = offlineSession(seeded(), speaker)
        session.loadHome()
        session.tap(word(session, "want"))
        assertEquals(listOf("want"), speaker.spoken)
        assertTrue("want plays its bundled clip", speaker.events.single().clip)

        // A lone I is spoken by the device voice: the clip would say the letter.
        speaker.spoken.clear(); speaker.events.clear()
        session.tap(word(session, "I"))
        assertFalse(speaker.events.single().clip)
    }

    @Test
    fun speakPlaysEachClipInOrderAndJoinsDeviceVoiceWords() = runTest {
        val speaker = RecordingSpeaker()
        val session = offlineSession(seeded(), speaker, prefs = com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore(
            com.davidgeorgehope.hopesvoice.data.ProfilePreferences(messageBar = com.davidgeorgehope.hopesvoice.data.MessageBarSettings(speakOnTap = false)),
        ))
        session.loadHome()
        for (label in listOf("I", "want", "more")) session.tap(word(session, label))
        session.addPhraseToMessageBar("cookies")
        session.speakBar()
        assertEquals(listOf("I", "want", "more", "cookies"), speaker.spoken)
        assertEquals(listOf(false, true, true, false), speaker.events.map { it.clip })
    }

    @Test
    fun deviceVoiceSettingAndRenamedButtonsSkipTheClip() = runTest {
        val dir = seeded()
        val speaker = RecordingSpeaker()
        val prefs = com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore()
        val overlays = com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore()
        val session = offlineSession(dir, speaker, prefs = prefs, overlays = overlays)
        session.loadHome()
        prefs.write(prefs.read().copy(voice = prefs.read().voice.copy(buttonsUseDeviceVoice = true)))
        session.tap(word(session, "want"))
        assertFalse("Buttons speak with: a voice on this device", speaker.events.last().clip)

        prefs.write(prefs.read().copy(voice = prefs.read().voice.copy(buttonsUseDeviceVoice = false)))
        overlays.write(overlays.read().copy(labels = mapOf("more" to "more please")))
        session.loadHome()
        session.tap(word(session, "more please"))
        assertEquals("more please", speaker.spoken.last())
        assertFalse("a renamed button says its new words", speaker.events.last().clip)
    }

    @Test
    fun aCaregiverRecordingStillWinsOverTheClip() = runTest {
        val speaker = RecordingSpeaker()
        val voices = com.davidgeorgehope.hopesvoice.data.MemoryVoiceStore()
        voices.write("want", byteArrayOf(1, 2, 3))
        val session = offlineSession(seeded(), speaker, voices = voices)
        session.loadHome()
        session.tap(word(session, "want"))
        assertTrue(speaker.events.single().recording)
    }

    @Test
    fun anInstallSeededBeforeTheClipsGetsThemWithoutReplacingAny() {
        val dir = Files.createTempDirectory("hv-starter-old-").toFile()
        val store = AssetStore(dir)
        store.writeAudio("want", byteArrayOf(9, 9, 9))
        val slugs = StarterPack.installVoices(store, open)
        assertEquals(36, slugs.size)
        assertTrue(store.readAudio("want")!!.contentEquals(byteArrayOf(9, 9, 9)))
        assertTrue(store.hasAudio("more"))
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
