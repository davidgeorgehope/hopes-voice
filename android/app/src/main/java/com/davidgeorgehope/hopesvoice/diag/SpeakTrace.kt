package com.davidgeorgehope.hopesvoice.diag

import java.io.File

/**
 * What the app said and how fast it answered, one line per event, in the same shape as the iOS
 * Documents/speak.log. Test and perf builds only: [file] stays null unless a launch hook sets it.
 */
object SpeakTrace {
    @Volatile
    var file: File? = null

    @Synchronized
    fun log(line: String) {
        val target = file ?: return
        runCatching { target.appendText(line.replace('\n', ' ') + "\n") }
    }
}
