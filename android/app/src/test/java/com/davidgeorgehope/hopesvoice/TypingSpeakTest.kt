package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.TypingSpeak
import com.davidgeorgehope.hopesvoice.data.TypingSpeakSettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TypingSpeakTest {
    private val off = TypingSpeakSettings.OFF
    private val defaults = TypingSpeakSettings.DEFAULT

    @Test
    fun defaultSpeaksTheSentenceWhenAPeriodIsTyped() {
        assertEquals("The cat sat.", TypingSpeak.speech("The cat sat", ".", defaults))
        assertNull(TypingSpeak.speech("ca", "t", defaults))
        assertNull(TypingSpeak.speech("cat", " ", defaults))
    }

    @Test
    fun lettersSpeaksTheNewLetter() {
        val settings = TypingSpeakSettings(letters = true, words = false, sentences = false, punctuation = false)
        assertEquals("t", TypingSpeak.speech("ca", "t", settings))
        assertNull(TypingSpeak.speech("cat", " ", settings))
    }

    @Test
    fun wordsSpeaksTheWordOnSpace() {
        val settings = TypingSpeakSettings(letters = false, words = true, sentences = false, punctuation = false)
        assertEquals("cat", TypingSpeak.speech("the cat", " ", settings))
        assertNull(TypingSpeak.speech("", " ", settings))
    }

    @Test
    fun sentenceTakesPriorityOverTheWordOnAPeriod() {
        val settings = TypingSpeakSettings(letters = false, words = true, sentences = true, punctuation = false)
        assertEquals(listOf("The cat sat."), TypingSpeak.utterances("The cat sat", ".", settings))
    }

    @Test
    fun punctuationSaysTheMarkName() {
        val settings = TypingSpeakSettings(letters = false, words = false, sentences = false, punctuation = true)
        assertEquals("period", TypingSpeak.speech("Hi", ".", settings))
        assertEquals("question mark", TypingSpeak.speech("Hi", "?", settings))
        assertEquals("exclamation mark", TypingSpeak.speech("Hi", "!", settings))
        assertEquals("comma", TypingSpeak.speech("Hi", ",", settings))
    }

    @Test
    fun punctuationThenSentence() {
        val settings = TypingSpeakSettings(letters = false, words = false, sentences = true, punctuation = true)
        assertEquals("period. The cat sat.", TypingSpeak.speech("The cat sat", ".", settings))
    }

    @Test
    fun secondSentenceStartsAfterTheLastEnder() {
        assertEquals("The cat sat.", TypingSpeak.speech("Hi. The cat sat", ".", defaults))
    }

    @Test
    fun aLonelyPeriodIsSilentForSentences() {
        assertNull(TypingSpeak.speech("  ", ".", defaults))
        assertNull(TypingSpeak.speech("", ".", defaults))
    }

    @Test
    fun apostropheDoesNotFinishAWord() {
        val settings = TypingSpeakSettings(letters = false, words = true, sentences = false, punctuation = false)
        assertNull(TypingSpeak.speech("don", "'", settings))
        assertEquals("don't", TypingSpeak.speech("don't", " ", settings))
    }

    @Test
    fun questionAndExclamationEndASentence() {
        assertEquals("Want juice?", TypingSpeak.speech("Want juice", "?", defaults))
        assertEquals("Yes!", TypingSpeak.speech("Yes", "!", defaults))
    }

    @Test
    fun nothingIsSpokenWhenEverythingIsOff() {
        assertNull(TypingSpeak.speech("The cat sat", ".", off))
        assertNull(TypingSpeak.speech("c", "a", off))
    }

    @Test
    fun punctuationNameIsPlainLanguage() {
        assertEquals("period", TypingSpeak.punctuationName("."))
        assertEquals("question mark", TypingSpeak.punctuationName("?"))
        assertNull(TypingSpeak.punctuationName("a"))
    }
}
