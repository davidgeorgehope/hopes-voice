package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.MemorySyncServer
import com.davidgeorgehope.hopesvoice.data.MemorySyncStore
import com.davidgeorgehope.hopesvoice.data.RecordedVoice
import com.davidgeorgehope.hopesvoice.data.SyncError
import com.davidgeorgehope.hopesvoice.data.SyncHash
import com.davidgeorgehope.hopesvoice.data.SyncPlanner
import com.davidgeorgehope.hopesvoice.data.SyncWorker
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SyncEngineTest {
    private fun device(server: MemorySyncServer = MemorySyncServer()): Pair<MemorySyncStore, SyncWorker> {
        val store = MemorySyncStore()
        return store to SyncWorker(store, deviceName = "test")
    }

    private fun applyStaged(store: MemorySyncStore) {
        val plan = SyncPlanner.applyPlan(store) ?: return
        SyncPlanner.writeAndCommit(store, plan.first)
    }

    @Test
    fun editOnOneDeviceAppearsOnTheOther() {
        val server = MemorySyncServer()
        val (storeA, workerA) = device(server)
        val (storeB, workerB) = device(server)
        storeA.overlays = BoardOverlays(labels = mapOf("more" to "Again"), hidden = setOf("stop"))

        val pushed = workerA.sync("child1", server)
        assertTrue(pushed.pushed)
        assertEquals(1, pushed.version)

        val pulled = workerB.sync("child1", server)
        assertTrue(pulled.hasPendingUpdate)
        assertEquals(emptyMap<String, String>(), storeB.overlays.labels)

        applyStaged(storeB)
        assertEquals(mapOf("more" to "Again"), storeB.overlays.labels)
        assertEquals(setOf("stop"), storeB.overlays.hidden)
        assertNull(storeB.loadState().pending)
    }

    @Test
    fun unchangedBoardPushesNothing() {
        val server = MemorySyncServer()
        val (store, worker) = device(server)
        store.overlays = BoardOverlays(labels = mapOf("a" to "A"))
        worker.sync("child1", server)
        val puts = server.count("PUT /v1/sync/profiles/child1")
        val again = worker.sync("child1", server)
        assertFalse(again.pushed)
        assertFalse(again.hasPendingUpdate)
        assertEquals(puts, server.count("PUT /v1/sync/profiles/child1"))
        val second = worker.sync("child1", server)
        assertFalse(second.pushed)
    }

    @Test
    fun offlineKeepsTheSavedBoardAndThrowsAQuietError() {
        val server = MemorySyncServer()
        val (store, worker) = device(server)
        store.overlays = BoardOverlays(labels = mapOf("more" to "Again"))
        worker.sync("child1", server)
        server.reachable = false
        try {
            worker.sync("child1", server)
            throw AssertionError("expected offline")
        } catch (_: SyncError.Offline) {
        }
        assertEquals(mapOf("more" to "Again"), store.overlays.labels)
    }

    @Test
    fun concurrentEditsMergeAndLocalWinsAConflictOnTheSameKey() {
        val server = MemorySyncServer()
        val (storeA, workerA) = device(server)
        val (storeB, workerB) = device(server)
        storeA.overlays = BoardOverlays(labels = mapOf("a" to "start"))
        workerA.sync("child1", server)
        applyStaged(storeA)
        workerB.sync("child1", server)
        applyStaged(storeB)

        storeA.overlays = storeA.overlays.copy(labels = mapOf("a" to "mine", "b" to "only-a"))
        storeB.overlays = storeB.overlays.copy(labels = mapOf("a" to "theirs", "c" to "only-b"))
        workerA.sync("child1", server)
        workerB.sync("child1", server)
        applyStaged(storeB)
        // B pushed after a 412 retry: local (B) wins "a", both unique keys survive
        assertEquals("theirs", storeB.overlays.labels["a"])
        assertEquals("only-a", storeB.overlays.labels["b"])
        assertEquals("only-b", storeB.overlays.labels["c"])
    }

    @Test
    fun recordedVoiceIsUploadedAndAppliedOnTheOtherDevice() {
        val server = MemorySyncServer()
        val (storeA, workerA) = device(server)
        val (storeB, workerB) = device(server)
        val bytes = RecordedVoice.silentWav(durationSeconds = 0.05)
        storeA.recordings["juice"] = bytes
        val pushed = workerA.sync("child1", server)
        assertTrue(pushed.pushed)
        val pulled = workerB.sync("child1", server)
        assertTrue(pulled.hasPendingUpdate)
        applyStaged(storeB)
        assertTrue(storeB.recordings["juice"].contentEquals(bytes))
        assertEquals(SyncHash.sha256(bytes), SyncHash.sha256(storeB.recordings["juice"]!!))
    }

    @Test
    fun aBadTokenIsUnauthorizedAndLeavesTheBoardAlone() {
        val server = MemorySyncServer()
        val (store, worker) = device(server)
        store.overlays = BoardOverlays(labels = mapOf("a" to "A"))
        server.token = "wrong"
        try {
            worker.sync("child1", server)
            throw AssertionError("expected unauthorized")
        } catch (_: SyncError.Unauthorized) {
        }
        assertEquals(mapOf("a" to "A"), store.overlays.labels)
        assertEquals(0, store.loadState().baseVersion)
    }
}
