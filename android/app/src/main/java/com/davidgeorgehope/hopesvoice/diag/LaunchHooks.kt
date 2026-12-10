package com.davidgeorgehope.hopesvoice.diag

import android.content.Intent
import com.davidgeorgehope.hopesvoice.board.BoardViewModel
import com.davidgeorgehope.hopesvoice.data.BoardItem
import kotlinx.coroutines.delay
import java.io.File

/**
 * Launch extras for UI tests and the speed gate, mirroring the iOS launch arguments
 * (-ClearImportedBoard, -ImportBoard PATH, -PerfHangWatch, -PerfBurst N, -StarterBoard B, -NotReady S). Only debug and perf builds honor them
 * (BuildConfig.TEST_HOOKS); a release build ignores every extra here.
 */
data class LaunchHooks(
    val enabled: Boolean,
    val clearImportedBoard: Boolean = false,
    val importBoard: String? = null,
    val perfTrace: Boolean = false,
    val hangWatch: Boolean = false,
    val burstRounds: Int = 0,
    /** -StarterBoard aFewWords|coreWords|coreAndFolders and -NotReady hidden|comingSoon, as iOS (#172). */
    val starterBoard: com.davidgeorgehope.hopesvoice.data.StarterBoard? = null,
    val notReady: com.davidgeorgehope.hopesvoice.data.NotReadyStyle? = null,
) {
    val perf: Boolean get() = perfTrace || hangWatch || burstRounds > 0

    /** A relative board path resolves inside [base] (the app's external files folder), like the iOS Documents folder. */
    fun boardFile(base: File): File? {
        val path = importBoard?.takeIf { it.isNotBlank() } ?: return null
        val file = File(path)
        return if (file.isAbsolute) file else File(base, path)
    }

    companion object {
        const val CLEAR_IMPORTED_BOARD = "ClearImportedBoard"
        const val IMPORT_BOARD = "ImportBoard"
        const val PERF_TRACE = "PerfTrace"
        const val PERF_HANG_WATCH = "PerfHangWatch"
        const val PERF_BURST = "PerfBurst"
        const val STARTER_BOARD = "StarterBoard"
        const val NOT_READY = "NotReady"

        fun from(intent: Intent?, allowed: Boolean): LaunchHooks {
            if (!allowed || intent == null) return LaunchHooks(enabled = allowed)
            return LaunchHooks(
                enabled = true,
                clearImportedBoard = intent.getBooleanExtra(CLEAR_IMPORTED_BOARD, false),
                importBoard = intent.getStringExtra(IMPORT_BOARD),
                perfTrace = intent.getBooleanExtra(PERF_TRACE, false),
                hangWatch = intent.getBooleanExtra(PERF_HANG_WATCH, false),
                burstRounds = intent.getIntExtra(PERF_BURST, 0),
                starterBoard = com.davidgeorgehope.hopesvoice.data.StarterBoard.decode(intent.getStringExtra(STARTER_BOARD)),
                notReady = com.davidgeorgehope.hopesvoice.data.NotReadyStyle.decode(intent.getStringExtra(NOT_READY)),
            )
        }
    }
}

/**
 * The same hurried taps as the iOS BurstDriver, through the call every board button makes ([BoardViewModel.onTap]),
 * 150 to 250 ms apart: first word, second word, first folder, first word inside it, Home, repeated.
 */
object BurstDriver {
    suspend fun run(model: BoardViewModel, rounds: Int, refreshHz: Float) {
        delay(3_000)
        val gaps = longArrayOf(200, 150, 250, 180, 220)
        var step = 0
        fun nextGap(): Long = gaps[step++ % gaps.size]
        suspend fun press(item: BoardItem?) {
            if (item == null) return
            delay(60)
            model.onTap(item)
            delay(nextGap())
        }
        SpeakTrace.log("perf burst-start")
        val frames = FrameCounter(refreshHz)
        frames.start()
        repeat(rounds) {
            val items = model.state.value.items
            val words = items.filterIsInstance<BoardItem.Word>()
            press(words.getOrNull(0))
            press(words.getOrNull(1))
            press(items.firstOrNull { it is BoardItem.Folder })
            press(model.state.value.items.firstOrNull { it is BoardItem.Word })
            model.goHome()
            delay(nextGap())
        }
        delay(1_500)
        val strip = model.state.value.strip.chips.joinToString("|") { it.spokenText }
        SpeakTrace.log("perf burst-frames ${frames.stop()}")
        SpeakTrace.log("perf burst-done rounds=$rounds strip=$strip")
    }
}
