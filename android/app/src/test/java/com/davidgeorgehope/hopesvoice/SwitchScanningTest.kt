package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.SwitchScanGroup
import com.davidgeorgehope.hopesvoice.data.SwitchScanMode
import com.davidgeorgehope.hopesvoice.data.SwitchScanPattern
import com.davidgeorgehope.hopesvoice.data.SwitchScanSettings
import com.davidgeorgehope.hopesvoice.data.SwitchScanSpeed
import com.davidgeorgehope.hopesvoice.data.SwitchScanTarget
import com.davidgeorgehope.hopesvoice.data.SwitchScanner
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SwitchScanningTest {
    @Test
    fun defaultSettingsAreOff() {
        assertEquals(SwitchScanMode.OFF, SwitchScanSettings.DEFAULT.mode)
        assertEquals(SwitchScanSpeed.MEDIUM, SwitchScanSettings.DEFAULT.speed)
        assertTrue(SwitchScanSettings.DEFAULT.pauseOnFirst)
        assertFalse(SwitchScanSettings.DEFAULT.speakName)
        assertEquals("space", SwitchScanSettings.DEFAULT.selectKey)
        assertEquals("return", SwitchScanSettings.DEFAULT.nextKey)
        assertEquals(SwitchScanPattern.ITEM, SwitchScanSettings.DEFAULT.pattern)
    }

    @Test
    fun modeTitlesUsePlainWords() {
        assertEquals("Off", SwitchScanMode.OFF.title)
        assertEquals("Moves by itself", SwitchScanMode.AUTO.title)
        assertEquals("I press to move", SwitchScanMode.STEP.title)
        assertEquals("Slow", SwitchScanSpeed.SLOW.title)
        assertEquals("Medium", SwitchScanSpeed.MEDIUM.title)
        assertEquals("Fast", SwitchScanSpeed.FAST.title)
        assertTrue(SwitchScanSpeed.SLOW.seconds > SwitchScanSpeed.MEDIUM.seconds)
        assertTrue(SwitchScanSpeed.MEDIUM.seconds > SwitchScanSpeed.FAST.seconds)
        assertTrue(SwitchScanSpeed.MEDIUM.firstPauseSeconds > SwitchScanSpeed.MEDIUM.seconds)
        assertEquals("One at a time", SwitchScanPattern.ITEM.title)
        assertEquals("Rows, then items", SwitchScanPattern.ROW.title)
    }

    @Test
    fun moveNextWrapsAndSelectCallsActivate() {
        val scanner = SwitchScanner()
        val activated = mutableListOf<String>()
        scanner.onActivate = { activated.add(it.id) }
        scanner.setTargets(
            listOf(
                SwitchScanTarget("speakSentence", "Speak", SwitchScanGroup.BAR),
                SwitchScanTarget("coreWord-want", "want", SwitchScanGroup.CORE),
                SwitchScanTarget("card-more", "more", SwitchScanGroup.BOARD),
            ),
        )
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.STEP))
        assertEquals("speakSentence", scanner.currentID)
        scanner.moveNext()
        assertEquals("coreWord-want", scanner.currentID)
        scanner.moveNext()
        assertEquals("card-more", scanner.currentID)
        scanner.moveNext()
        assertEquals("speakSentence", scanner.currentID)
        scanner.select()
        assertEquals(listOf("speakSentence"), activated)
    }

    @Test
    fun stepKeysSelectAndMove() {
        val scanner = SwitchScanner()
        var activated = 0
        scanner.onActivate = { activated += 1 }
        scanner.setTargets(
            listOf(
                SwitchScanTarget("a", "A", SwitchScanGroup.BAR),
                SwitchScanTarget("b", "B", SwitchScanGroup.CORE),
            ),
        )
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.STEP, selectKey = "space", nextKey = "return"))
        assertTrue(scanner.handleKey(" "))
        assertEquals(1, activated)
        assertTrue(scanner.handleKey("enter"))
        assertEquals("b", scanner.currentID)
        assertFalse(scanner.handleKey("tab"))
    }

    @Test
    fun offIgnoresKeysAndClearsHighlight() {
        val scanner = SwitchScanner()
        scanner.setTargets(listOf(SwitchScanTarget("a", "A", SwitchScanGroup.BAR)))
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.OFF))
        assertFalse(scanner.isOn)
        assertNull(scanner.currentID)
        assertFalse(scanner.handleKey("space"))
    }

    @Test
    fun setTargetsKeepsTheCurrentItemWhenItRemains() {
        val scanner = SwitchScanner()
        scanner.setTargets(
            listOf(
                SwitchScanTarget("a", "A", SwitchScanGroup.BAR),
                SwitchScanTarget("b", "B", SwitchScanGroup.CORE),
            ),
        )
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.STEP))
        scanner.moveNext()
        assertEquals("b", scanner.currentID)
        scanner.setTargets(
            listOf(
                SwitchScanTarget("b", "B", SwitchScanGroup.CORE),
                SwitchScanTarget("c", "C", SwitchScanGroup.BOARD),
            ),
        )
        assertEquals("b", scanner.currentID)
    }

    @Test
    fun normalizedKeys() {
        assertEquals("space", SwitchScanner.normalizedKey(" "))
        assertEquals("space", SwitchScanner.normalizedKey("Spacebar"))
        assertEquals("return", SwitchScanner.normalizedKey("Enter"))
        assertEquals("tab", SwitchScanner.normalizedKey("\t"))
        assertEquals("a", SwitchScanner.normalizedKey("A"))
    }

    @Test
    fun spokenCueUsesTheTargetName() {
        val scanner = SwitchScanner()
        val cues = mutableListOf<String>()
        scanner.onCue = { cues.add(it) }
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.STEP, speakName = true))
        scanner.setTargets(
            listOf(
                SwitchScanTarget("speakSentence", "Speak", SwitchScanGroup.BAR),
                SwitchScanTarget("coreWord-want", "want", SwitchScanGroup.CORE),
            ),
        )
        assertEquals("Speak", cues.last())
        scanner.moveNext()
        assertEquals("want", cues.last())
    }

    @Test
    fun autoAdvanceUsesFirstPauseThenInterval() {
        val waits = mutableListOf<Double>()
        val pending = mutableListOf<() -> Unit>()
        val scanner = SwitchScanner { seconds, action ->
            waits.add(seconds)
            pending.add(action)
            ({ })
        }
        scanner.setTargets(
            listOf(
                SwitchScanTarget("a", "A", SwitchScanGroup.BAR),
                SwitchScanTarget("b", "B", SwitchScanGroup.CORE),
            ),
        )
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.AUTO, speed = SwitchScanSpeed.MEDIUM, pauseOnFirst = true))
        assertEquals("a", scanner.currentID)
        assertEquals(SwitchScanSpeed.MEDIUM.firstPauseSeconds, waits.last(), 0.0)
        pending.last().invoke()
        assertEquals("b", scanner.currentID)
        assertEquals(SwitchScanSpeed.MEDIUM.seconds, waits.last(), 0.0)
    }

    @Test
    fun rowPatternSelectsARowThenAnItem() {
        val scanner = SwitchScanner()
        val activated = mutableListOf<String>()
        scanner.onActivate = { activated.add(it.id) }
        scanner.setTargets(
            listOf(
                SwitchScanTarget("speakSentence", "Speak", SwitchScanGroup.BAR),
                SwitchScanTarget("card-juice", "juice", SwitchScanGroup.BOARD, row = 0),
                SwitchScanTarget("card-milk", "milk", SwitchScanGroup.BOARD, row = 0),
                SwitchScanTarget("card-car", "car", SwitchScanGroup.BOARD, row = 1),
            ),
        )
        scanner.apply(SwitchScanSettings(mode = SwitchScanMode.STEP, pattern = SwitchScanPattern.ROW))
        assertEquals("row-bar", scanner.currentID)
        scanner.moveNext()
        assertEquals("row-board-0", scanner.currentID)
        scanner.select()
        assertEquals("card-juice", scanner.currentID)
        scanner.moveNext()
        assertEquals("card-milk", scanner.currentID)
        scanner.select()
        assertEquals(listOf("card-milk"), activated)
    }
}
