package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.CellStyle
import com.davidgeorgehope.hopesvoice.data.GridCoord
import com.davidgeorgehope.hopesvoice.data.JsonValue
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.SyncDoc
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SyncDocTest {
    private fun doc(
        labels: Map<String, String> = emptyMap(),
        hidden: List<String> = emptyList(),
        images: Map<String, String> = emptyMap(),
    ) = SyncDoc(overlays = SyncDoc.Overlays(labels = labels, hidden = hidden), images = images)

    @Test
    fun remoteOnlyChangeWins() {
        val base = doc(labels = mapOf("a" to "one"))
        val merged = SyncDoc.merge(base, base, doc(labels = mapOf("a" to "two")))
        assertEquals(mapOf("a" to "two"), merged.overlays.labels)
    }

    @Test
    fun localOnlyChangeIsKept() {
        val base = doc(labels = mapOf("a" to "one"))
        val merged = SyncDoc.merge(base, doc(labels = mapOf("a" to "mine")), base)
        assertEquals(mapOf("a" to "mine"), merged.overlays.labels)
    }

    @Test
    fun editsToDifferentKeysBothSurvive() {
        val base = doc(labels = mapOf("a" to "one", "b" to "two"))
        val merged = SyncDoc.merge(
            base,
            doc(labels = mapOf("a" to "mine", "b" to "two")),
            doc(labels = mapOf("a" to "one", "b" to "theirs")),
        )
        assertEquals(mapOf("a" to "mine", "b" to "theirs"), merged.overlays.labels)
    }

    @Test
    fun sameKeyConflictLocalWins() {
        val base = doc(labels = mapOf("a" to "one"))
        val merged = SyncDoc.merge(base, doc(labels = mapOf("a" to "mine")), doc(labels = mapOf("a" to "theirs")))
        assertEquals("mine", merged.overlays.labels["a"])
    }

    @Test
    fun remoteDeleteRemovesKeyUnlessLocalChangedIt() {
        val base = doc(labels = mapOf("a" to "one", "b" to "two"))
        val merged = SyncDoc.merge(base, base, doc(labels = mapOf("b" to "two")))
        assertEquals(mapOf("b" to "two"), merged.overlays.labels)
    }

    @Test
    fun hiddenIsMergedAsASet() {
        val base = doc(hidden = listOf("x", "y"))
        val merged = SyncDoc.merge(
            base,
            doc(hidden = listOf("x", "y", "mine")),
            doc(hidden = listOf("y", "theirs")),
        )
        assertEquals(listOf("mine", "theirs", "y"), merged.overlays.hidden)
    }

    @Test
    fun comingSoonIsMergedAsASet() {
        val base = SyncDoc(overlays = SyncDoc.Overlays(comingSoon = listOf("x", "y")))
        val local = SyncDoc(overlays = SyncDoc.Overlays(comingSoon = listOf("x", "y", "mine")))
        val remote = SyncDoc(overlays = SyncDoc.Overlays(comingSoon = listOf("y", "theirs")))
        assertEquals(listOf("mine", "theirs", "y"), SyncDoc.merge(base, local, remote).overlays.comingSoon)
    }

    @Test
    fun positionsMergePerCell() {
        val base = SyncDoc(overlays = SyncDoc.Overlays(positions = mapOf("" to mapOf("a" to GridCoord(0, 0), "b" to GridCoord(0, 1)))))
        val local = SyncDoc(overlays = SyncDoc.Overlays(positions = mapOf("" to mapOf("a" to GridCoord(2, 2), "b" to GridCoord(0, 1)))))
        val remote = SyncDoc(overlays = SyncDoc.Overlays(positions = mapOf("" to mapOf("a" to GridCoord(0, 0), "b" to GridCoord(3, 3)))))
        val merged = SyncDoc.merge(base, local, remote)
        assertEquals(GridCoord(2, 2), merged.overlays.positions[""]?.get("a"))
        assertEquals(GridCoord(3, 3), merged.overlays.positions[""]?.get("b"))
    }

    @Test
    fun boardRemoteWinsUnlessLocalChangedIt() {
        val base = SyncDoc(board = JsonValue.Obj(mapOf("v" to JsonValue.IntNum(1))))
        val local = base
        val remote = SyncDoc(board = JsonValue.Obj(mapOf("v" to JsonValue.IntNum(2))))
        assertEquals(remote.board, SyncDoc.merge(base, local, remote).board)
        val localChanged = SyncDoc(board = JsonValue.Obj(mapOf("v" to JsonValue.IntNum(3))))
        assertEquals(localChanged.board, SyncDoc.merge(base, localChanged, remote).board)
    }

    @Test
    fun integerValuedDoubleEqualsIntSoARoundTripIsNotAnEdit() {
        val a = SyncDoc(board = JsonValue.Obj(mapOf("rate" to JsonValue.IntNum(1))))
        val b = SyncDoc(board = JsonValue.Obj(mapOf("rate" to JsonValue.DoubleNum(1.0))))
        assertEquals(a, b)
        val c = SyncDoc(board = JsonValue.Obj(mapOf("rate" to JsonValue.DoubleNum(1.5))))
        assertNotEquals(a, c)
    }

    @Test
    fun decodesWhatTheServerSends() {
        val sha = "a".repeat(64)
        val json = """{"format":"bestwishes.sync/v1","board":null,
         "overlays":{"hidden":["stop"],"order":{"":["a","b"]},"labels":{"more":"Again"},
          "positions":{"":{"more":{"row":1,"col":2}}},"speak":{},
          "styles":{"more":{"backgroundHex":"FFD0D0","borderHex":"1C1A17"}}},
         "images":{"more":"$sha"}}"""
        val decoded = SyncDoc.decode(json)
        assertEquals(listOf("stop"), decoded.overlays.hidden)
        assertEquals(GridCoord(1, 2), decoded.overlays.positions[""]?.get("more"))
        assertEquals("FFD0D0", decoded.overlays.styles["more"]?.backgroundHex)
        assertTrue(decoded.overlays.followUps.isEmpty())
        assertTrue(decoded.overlays.recordings.isEmpty())
        assertTrue(decoded.overlays.comingSoon.isEmpty())
        assertNull(decoded.history)
        val again = SyncDoc.decode(SyncDoc.encode(decoded))
        assertEquals(again, decoded)
    }

    @Test
    fun historyMergeUnionsByIdAndHonoursALocalClear() {
        val a = MessageHistoryItem(id = "00000000-0000-0000-0000-00000000000a", spokenAtMs = 1000, parts = listOf(MessageHistoryItem.Part("i", "I")))
        val b = MessageHistoryItem(id = "00000000-0000-0000-0000-00000000000b", spokenAtMs = 2000, parts = listOf(MessageHistoryItem.Part("want", "want")))
        var base = SyncDoc(history = listOf(a))
        var local = SyncDoc(history = listOf(a, b))
        var remote = SyncDoc(history = listOf(a))
        var merged = SyncDoc.merge(base, local, remote)
        assertEquals(setOf(a.id, b.id), merged.history!!.map { it.id }.toSet())

        local = SyncDoc(history = emptyList())
        merged = SyncDoc.merge(base, local, remote)
        assertEquals(emptyList<MessageHistoryItem>(), merged.history)

        val off = SyncDoc(history = null)
        remote = SyncDoc(history = listOf(a, b))
        merged = SyncDoc.merge(base, off, remote)
        assertEquals(setOf(a.id, b.id), merged.history!!.map { it.id }.toSet())
    }

    @Test
    fun recordingsMergeLikeOtherMaps() {
        val base = SyncDoc(overlays = SyncDoc.Overlays(recordings = mapOf("go" to "aaa")))
        val local = SyncDoc(overlays = SyncDoc.Overlays(recordings = mapOf("go" to "aaa", "want" to "bbb")))
        val remote = SyncDoc(overlays = SyncDoc.Overlays(recordings = mapOf("go" to "ccc")))
        val merged = SyncDoc.merge(base, local, remote)
        assertEquals("ccc", merged.overlays.recordings["go"])
        assertEquals("bbb", merged.overlays.recordings["want"])
    }
}
