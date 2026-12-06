package com.davidgeorgehope.hopesvoice.diag

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.view.Choreographer
import java.util.Locale

/**
 * How fast the app answers a touch, measured the way the iOS PerfTrace does so ios/scripts/perf-gate.py can read
 * both logs: `perf kind=… ms=…` lines in [SpeakTrace]. Off unless a perf launch hook calls [enable].
 *
 * settle(kind): from the touch to the end of the last main-thread message that did real work (over 0.7 ms),
 * once the main thread has been quiet for 120 ms, capped at 2 s. Main-looper messages stand in for iOS run-loop passes.
 * Android loads boards off the main thread, so a load started by the touch holds the measurement open ([hold]) until
 * its result is published; otherwise a quiet main thread waiting on a slow load would end it early. Held: capped at 10 s.
 */
object PerfTrace {
    @Volatile
    var enabled: Boolean = false
        private set

    private const val QUIET_NS = 120_000_000L
    private const val BUSY_NS = 700_000L
    private const val CAP_NS = 2_000_000_000L
    private const val HELD_CAP_NS = 10_000_000_000L

    private val lock = Any()
    private val starts = HashMap<String, Long>()
    private val main = Handler(Looper.getMainLooper())
    private val watchers = LinkedHashMap<String, Watcher>()
    private var passStart = 0L
    private var hangWatch = false
    private var launchLogged = false

    private class Watcher(val kind: String, val start: Long) {
        var lastBusyEnd = start
        var done = false
        var holds = 0
        var wasHeld = false
    }

    /** Main thread. Keeps every open settle measurement open until [release]; returns what to release. */
    fun hold(): List<Any> {
        if (!enabled) return emptyList()
        val open = watchers.values.filter { !it.done }
        open.forEach { it.holds += 1; it.wasHeld = true }
        return open
    }

    /** Main thread, right after the held work's result was published. */
    fun release(held: List<Any>) {
        if (held.isEmpty()) return
        val now = System.nanoTime()
        held.forEach { (it as Watcher).apply { holds -= 1; lastBusyEnd = maxOf(lastBusyEnd, now) } }
    }

    /** Call on the main thread, once, before the first frame. */
    fun enable(watchBlocks: Boolean) {
        if (enabled) return
        enabled = true
        hangWatch = watchBlocks
        Looper.getMainLooper().setMessageLogging { line ->
            if (line.startsWith(">")) {
                passStart = System.nanoTime()
            } else if (line.startsWith("<")) {
                onPassEnd(passStart, System.nanoTime())
            }
        }
    }

    private fun onPassEnd(start: Long, end: Long) {
        val took = end - start
        if (took > BUSY_NS) watchers.values.forEach { if (!it.done) it.lastBusyEnd = end }
        if (hangWatch && took > 16_000_000L) {
            val ms = took / 1e6
            record(if (ms > 100) "hang" else "block", ms)
        }
    }

    fun begin(kind: String) {
        if (!enabled) return
        val now = System.nanoTime()
        synchronized(lock) { starts[kind] = now }
    }

    fun end(kind: String, detail: String = "") {
        if (!enabled) return
        val now = System.nanoTime()
        val began = synchronized(lock) { starts.remove(kind) } ?: return
        record(kind, (now - began) / 1e6, detail)
    }

    fun record(kind: String, ms: Double, detail: String = "") {
        SpeakTrace.log(String.format(Locale.US, "perf kind=%s ms=%.1f%s", kind, ms, if (detail.isEmpty()) "" else " $detail"))
    }

    /** Call on the main thread, at the touch. A newer settle of the same kind replaces an older one. */
    fun settle(kind: String) {
        if (!enabled) return
        val watcher = Watcher(kind, System.nanoTime())
        watchers[kind]?.done = true
        watchers[kind] = watcher
        fun check() {
            if (watcher.done) return
            val now = System.nanoTime()
            val cap = if (watcher.wasHeld) HELD_CAP_NS else CAP_NS
            val quiet = watcher.holds == 0 && now - watcher.lastBusyEnd >= QUIET_NS * 9 / 10
            if (quiet || now - watcher.start >= cap) {
                watcher.done = true
                if (watchers[kind] === watcher) watchers.remove(kind)
                record(kind, (watcher.lastBusyEnd - watcher.start) / 1e6)
            } else {
                main.postDelayed({ check() }, 40)
            }
        }
        main.postDelayed({ check() }, 40)
    }

    /**
     * Android-only companion metrics: from the touch to the end of the frame that first shows its result
     * (`tap-shown` when the strip changes, `nav-shown` when the board changes). Settle also counts main-thread work
     * that iOS does off the main thread, such as the touch ripple, so these show when the child sees the answer.
     */
    fun markTouch(kind: String) = begin(kind)

    /** Call from composition when the result is applied; ends after the current frame's main-thread work. */
    fun shown(kind: String) {
        if (!enabled) return
        main.postAtFrontOfQueue { end(kind) }
    }

    /** The first frame is about to draw: log process start to here, then the draw itself. */
    fun launchAppeared() {
        if (!enabled || launchLogged) return
        launchLogged = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            record("launch-to-appear", (SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime()).toDouble())
        }
        settle("launch-draw")
    }
}

/** Counts frames the screen missed while it runs, like the iOS FrameCounter: every vsync gap longer than one frame. */
class FrameCounter(private val refreshHz: Float) {
    private var last = 0L
    private var frames = 0
    private var lost = 0
    private var worst = 0L
    private var started = 0L
    private var running = false
    private val expected get() = (1e9 / refreshHz).toLong()

    private val callback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!running) return
            if (last > 0) {
                val gap = frameTimeNanos - last
                val missed = Math.round(gap.toDouble() / expected).toInt() - 1
                if (missed > 0) {
                    lost += missed
                    worst = maxOf(worst, gap)
                }
            }
            last = frameTimeNanos
            frames += 1
            Choreographer.getInstance().postFrameCallback(this)
        }
    }

    fun start() {
        running = true
        started = System.nanoTime()
        Choreographer.getInstance().postFrameCallback(callback)
    }

    fun stop(): String {
        running = false
        val seconds = (System.nanoTime() - started) / 1e9
        return String.format(Locale.US, "seconds=%.1f drawn=%d lost=%d worstgapms=%.0f", seconds, frames, lost, worst / 1e6)
    }
}
