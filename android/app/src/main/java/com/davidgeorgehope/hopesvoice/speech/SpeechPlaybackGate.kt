package com.davidgeorgehope.hopesvoice.speech

import java.util.UUID

/**
 * Monotonic generation + active utterance gate for [AndroidTtsSpeaker] (#154).
 *
 * Every stop or flush advances [currentGeneration], invalidating in-flight steps and
 * late completion/error callbacks from earlier generations. Callers synchronize access
 * with a single lock.
 */
class SpeechPlaybackGate<T> {
    data class Started<T>(
        val generation: Long,
        val utteranceId: String,
        val item: T,
    )

    private var generation: Long = 0L
    private var activeUtteranceId: String? = null
    private var playing: Boolean = false
    private val queue = ArrayDeque<T>()

    val currentGeneration: Long get() = generation
    val currentUtteranceId: String? get() = activeUtteranceId
    val isPlaying: Boolean get() = playing
    val pendingCount: Int get() = queue.size

    fun canStart(tokenGeneration: Long): Boolean = tokenGeneration == generation

    fun stop(): Long {
        generation += 1L
        activeUtteranceId = null
        playing = false
        queue.clear()
        return generation
    }

    /**
     * Enqueue [items] atomically. When [flush] is true, bumps the generation and clears
     * any queued or active playback first. Returns the generation and the item to start now (if any).
     */
    fun enqueue(items: List<T>, flush: Boolean): Pair<Long, Started<T>?> {
        if (flush) {
            generation += 1L
            activeUtteranceId = null
            playing = false
            queue.clear()
        }
        items.forEach { queue.addLast(it) }
        val gen = generation
        return gen to startNext()
    }

    /**
     * Guard for an asynchronous step attempting to start with an earlier [tokenGeneration].
     * Returns null when the generation is stale.
     */
    fun tryStartStep(tokenGeneration: Long, item: T): Started<T>? {
        if (tokenGeneration != generation) return null
        val id = nextUtteranceId(generation)
        activeUtteranceId = id
        playing = true
        return Started(generation, id, item)
    }

    /**
     * Handle completion or error for a known [tokenGeneration] (and optional [utteranceId]).
     * Stale callbacks from stopped or replaced generations are ignored.
     */
    fun onFinished(tokenGeneration: Long, utteranceId: String? = null): Started<T>? {
        if (tokenGeneration != generation) return null
        if (utteranceId != null && utteranceId != activeUtteranceId) return null
        activeUtteranceId = null
        playing = false
        return startNext()
    }

    /**
     * Handle completion or error from Android TTS using its generation-scoped [utteranceId].
     * Ignored unless [utteranceId] matches the active utterance.
     */
    fun onUtteranceFinished(utteranceId: String?): Started<T>? {
        if (utteranceId == null || utteranceId != activeUtteranceId) return null
        activeUtteranceId = null
        playing = false
        return startNext()
    }

    private fun startNext(): Started<T>? {
        if (playing) return null
        val next = if (queue.isEmpty()) null else queue.removeFirst()
        if (next == null) return null
        val id = nextUtteranceId(generation)
        activeUtteranceId = id
        playing = true
        return Started(generation, id, next)
    }

    companion object {
        fun nextUtteranceId(generation: Long): String = "hv-$generation-${UUID.randomUUID()}"
    }
}
