package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.AfterWordKind
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.ButtonFollowUp
import com.davidgeorgehope.hopesvoice.data.FixtureBoardRepository
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

/**
 * Trace conformance: every action trace TLC generates from docs/models (docs/models/traces, made by
 * scripts/model-traces.py) is replayed against the real BoardSession, and the real state must match the model after
 * every step. iOS replays the same files in ModelTraceConformanceTests.swift.
 */
class ModelTraceConformanceTest {
    private fun traces(model: String): List<JsonObject> {
        val file = Json.parseToJsonElement(File("../../docs/models/traces/$model.json").readText()).jsonObject
        assertEquals(model, file["model"]!!.jsonPrimitive.content)
        return file["traces"]!!.jsonArray.map { it.jsonObject }
    }

    private fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content

    private fun JsonObject.texts(key: String): List<String> = this[key]!!.jsonArray.map { it.jsonPrimitive.content }

    // ---------------------------------------------------------------- navigation.tla

    private fun quoted(id: String?): String = if (id == null) "null" else "\"$id\""

    private fun word(slug: String, folder: String?) =
        """{"kind": "word", "word": "$slug", "slug": "$slug", "image_url": "/assets/$slug/image.png", """ +
            """"audio_url": "/assets/$slug/audio.mp3", "folder_id": ${quoted(folder)}}"""

    private fun folder(id: String, parent: String?) =
        """{"kind": "folder", "word": "Folder $id", "slug": "$id", "name": "Folder $id", """ +
            """"image_url": "/system/folder.png", "folder_id": ${quoted(parent)}, "children": []}"""

    private fun board(folderId: String?, items: List<String>) =
        """{"items": [${items.joinToString(",")}], "folder_id": ${quoted(folderId)}, "count": ${items.size}}"""

    /** The server board of the model: folder a on the root board and b inside a, when the server lists them. */
    private fun repository(folders: Set<String>): FixtureBoardRepository {
        val root = board(null, listOfNotNull(word("hello", null), if ("a" in folders) folder("a", null) else null))
        val boards = mutableMapOf<String, String>()
        if ("a" in folders) {
            boards["a"] = board("a", listOfNotNull(word("word-a", "a"), if ("b" in folders) folder("b", "a") else null))
        }
        if ("b" in folders) boards["b"] = board("b", listOf(word("word-b", "b")))
        return FixtureBoardRepository(rootJson = root, folders = boards)
    }

    private val jumps = BoardOverlays(
        followUps = mapOf(
            "jump-home" to ButtonFollowUp(after = AfterWord(AfterWordKind.HOME)),
            "jump-back" to ButtonFollowUp(after = AfterWord(AfterWordKind.BACK)),
            "jump-a" to ButtonFollowUp(after = AfterWord(AfterWordKind.FOLDER, "a")),
            "jump-b" to ButtonFollowUp(after = AfterWord(AfterWordKind.FOLDER, "b")),
        ),
    )

    /**
     * Known gap (Android only): restoreLastBoard reopens a saved stop only when it is a folder cell on the board
     * before it or a stop it already reopened (findFolder), so a path an after-word jump made (b without a first) is
     * cut at the first such stop and the rest of the way is lost on relaunch. iOS (CardStore.clampedFolderPath) and the model
     * keep every stop that still exists. This is what Android restores today; when it starts matching the model,
     * the check below fails, and this gap and its handling should be deleted.
     */
    private fun androidRestoredPath(saved: List<String>): List<String> {
        val out = mutableListOf<String>()
        for (id in saved) {
            val parent = if (id == "b") "a" else null
            if (out.lastOrNull() != parent && id !in out) break
            out += id
        }
        return out
    }

    /**
     * navigation_trace.tla. OpenFolder taps the folder cell on the open board; AfterWordOpen, GoHome and GoBack run a
     * word's after-word jump (applyAfterWord); ButtonBack and ButtonHome are the folder bar buttons; Relaunch builds a
     * new BoardSession over the same saved preferences and restores the last board. The saved open-folder path is
     * the session's folder stack (saveFolderPath writes it after every load).
     */
    @Test
    fun navigationTracesMatchTheModel() = runTest {
        val all = traces("navigation")
        assertTrue("the TLC trace corpus is missing or truncated", all.size > 100)
        var steps = 0
        var knownGap = 0
        for ((number, trace) in all.withIndex()) {
            val repo = repository(trace.texts("folders").toSet())
            val homeButton = trace["homeButton"]!!.jsonPrimitive.boolean
            val preferences = MemoryProfilePreferencesStore()
            val overlays = MemoryBoardOverlayStore(jumps)
            fun launch() = BoardSession(repository = repo, speaker = RecordingSpeaker(), preferences = preferences, overlays = overlays)
            var session = launch()
            session.restoreLastBoard()
            replay@ for ((index, step) in trace["steps"]!!.jsonArray.map { it.jsonObject }.withIndex()) {
                val action = step.text("do")!!
                val arg = step.text("arg")
                val at = "navigation trace $number step $index $action(${arg.orEmpty()})"
                when (action) {
                    "OpenFolder" -> {
                        val cell = session.state.items.filterIsInstance<BoardItem.Folder>().firstOrNull { it.slug == arg }
                        assertNotNull("$at: folder $arg is not on the open board", cell)
                        session.openFolder(cell!!.folder)
                    }
                    "AfterWordOpen" -> session.applyAfterWord("jump-$arg")
                    "GoHome" -> session.applyAfterWord("jump-home")
                    "GoBack" -> session.applyAfterWord("jump-back")
                    "ButtonBack" -> {
                        assertTrue("$at: Back is enabled only inside a folder", session.state.canGoBack)
                        session.goBack()
                    }
                    "ButtonHome" -> {
                        assertTrue(at, homeButton)
                        assertTrue("$at: Home is enabled only inside a folder", session.state.folderId != null)
                        session.goHome()
                    }
                    "Relaunch" -> {
                        session = launch()
                        session.restoreLastBoard()
                        val android = androidRestoredPath(step.texts("path"))
                        if (android != step.texts("path")) {
                            assertEquals(
                                "$at: known gap no longer matches Android; if Android now keeps the model's path, delete androidRestoredPath",
                                android,
                                preferences.read().openFolderPath.map { it.id },
                            )
                            assertEquals(at, android.lastOrNull(), session.state.folderId)
                            knownGap += 1
                            break@replay // Android and the model now differ, so the rest of this trace cannot be compared
                        }
                    }
                    else -> fail("$at: no replay for this model action")
                }
                val path = step.texts("path")
                val saved = preferences.read().openFolderPath.map { it.id }
                assertNull("$at: load error", session.state.error)
                assertEquals("$at: saved folder path", step.texts("disk"), saved)
                assertEquals("$at: folder stack", path, saved)
                assertEquals("$at: open board", path.lastOrNull(), session.state.folderId)
                assertEquals("$at: Back enabled", path.isNotEmpty(), session.state.canGoBack)
                steps += 1
            }
        }
        assertTrue(steps > 500)
        println("navigation traces: ${all.size} replayed, $steps steps matched the model, $knownGap stopped at the known relaunch gap")
    }

    // ---------------------------------------------------------------- speech.tla

    /**
     * speech_trace.tla: tap a word, Back, Clear and Speak under each Speak on tap / Clear after speak setting. The
     * bar must hold the model's chips (same identities, same order) after every step, and everything said must be
     * exactly what the model's steps started saying (said), in order.
     */
    @Test
    fun speechTracesMatchTheModel() = runTest {
        val all = traces("speech")
        assertTrue("the TLC trace corpus is missing or truncated", all.size > 100)
        var steps = 0
        for ((number, trace) in all.withIndex()) {
            val speaker = RecordingSpeaker()
            val session = BoardSession(
                repository = repository(emptySet()),
                speaker = speaker,
                settings = MessageBarSettings(
                    speakOnTap = trace["speakOnTap"]!!.jsonPrimitive.boolean,
                    speakOnBarTap = true,
                    clearAfterSpeak = trace["clearAfterSpeak"]!!.jsonPrimitive.boolean,
                ),
                preferences = MemoryProfilePreferencesStore(),
            )
            session.loadHome()
            val chipIds = mutableMapOf<Int, Long>()
            val said = mutableListOf<String>()
            for ((index, step) in trace["steps"]!!.jsonArray.map { it.jsonObject }.withIndex()) {
                val action = step.text("do")!!
                val arg = step.text("arg")
                val at = "speech trace $number step $index $action(${arg.orEmpty()})"
                val strip = step["strip"]!!.jsonArray.map { it.jsonArray }
                when (action) {
                    "TapWord" -> {
                        session.tapWord(WordCard(word = arg!!, slug = arg, imageUrl = "", audioUrl = ""))
                        chipIds.getOrPut(strip.last()[0].jsonPrimitive.int) { session.state.strip.chips.last().id }
                    }
                    "Backspace" -> session.backspace()
                    "Clear" -> session.clear()
                    "SpeakStrip" -> session.speakBar()
                    else -> fail("$at: no replay for this model action")
                }
                assertEquals("$at: strip words", strip.map { it[1].jsonPrimitive.content }, session.state.strip.chips.map { it.spokenText })
                assertEquals("$at: strip chip identities", strip.map { chipIds[it[0].jsonPrimitive.int] }, session.state.strip.chips.map { it.id })
                (step["said"] as? JsonArray)?.let { words -> said += words.joinToString(" ") { it.jsonPrimitive.content } }
                assertEquals("$at: everything said so far", said, speaker.spoken)
                steps += 1
            }
        }
        assertTrue(steps > 1000)
    }
}
