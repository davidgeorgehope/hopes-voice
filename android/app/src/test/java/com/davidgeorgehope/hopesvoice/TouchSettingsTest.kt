package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.RepeatTapGuard
import com.davidgeorgehope.hopesvoice.data.TouchSettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

class TouchSettingsTest {
    @Test
    fun waitsAreOffByDefaultAndKnownChoicesMatchIos() {
        val touch = TouchSettings.DEFAULT
        assertFalse(touch.usesHoldToSelect)
        assertFalse(touch.usesIgnoreRepeat)
        assertEquals(AfterWord.STAY, touch.afterWord)
        assertEquals(listOf(0.0, 0.2, 0.5, 1.0, 2.0, 3.0), TouchSettings.HOLD_TO_SELECT_CHOICES)
        assertEquals(listOf(0.0, 0.5, 1.0, 1.5, 2.0), TouchSettings.IGNORE_REPEAT_CHOICES)
    }

    @Test
    fun ignoredTapsDoNotRestartTheWait() {
        val guard = RepeatTapGuard()
        assertTrue(guard.accept(nowMs = 1_000, waitSeconds = 0.0))
        assertTrue(guard.accept(nowMs = 1_010, waitSeconds = 0.0))

        val wait = RepeatTapGuard()
        assertTrue(wait.accept(nowMs = 5_000, waitSeconds = 1.0))
        assertFalse(wait.accept(nowMs = 5_300, waitSeconds = 1.0))
        assertFalse(wait.accept(nowMs = 5_900, waitSeconds = 1.0))
        assertTrue(wait.accept(nowMs = 6_050, waitSeconds = 1.0))
    }

    @Test
    fun preferencesRoundTripAndOldFilesStayOff() {
        val dir = Files.createTempDirectory("hv-prefs-").toFile()
        val file = dir.resolve("preferences.json")
        val store = FileProfilePreferencesStore(file)
        store.write(
            ProfilePreferences(
                messageBar = MessageBarSettings(speakOnTap = false, speakOnBarTap = true, clearAfterSpeak = true),
                touch = TouchSettings(
                    holdToSelectSeconds = 0.5,
                    ignoreRepeatSeconds = 1.5,
                    afterWord = AfterWord.HOME,
                ),
                keepMessageHistory = false,
            ),
        )
        val again = FileProfilePreferencesStore(file).read()
        assertEquals(0.5, again.touch.holdToSelectSeconds)
        assertEquals(1.5, again.touch.ignoreRepeatSeconds)
        assertEquals(AfterWord.HOME, again.touch.afterWord)
        assertFalse(again.keepMessageHistory)
        assertFalse(again.messageBar.speakOnTap)
        assertTrue(again.messageBar.clearAfterSpeak)

        val old = FileProfilePreferencesStore.decode("""{"speakOnTap":true}""")
        assertNull(old.touch.holdToSelectSeconds)
        assertNull(old.touch.ignoreRepeatSeconds)
        assertEquals(AfterWord.STAY, old.touch.afterWord)
        assertTrue(old.keepMessageHistory)
    }
}
