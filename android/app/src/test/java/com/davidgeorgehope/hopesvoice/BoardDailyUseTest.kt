package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.board.BoardSession
import com.davidgeorgehope.hopesvoice.data.BoardPaging
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MemoryVoiceStore
import com.davidgeorgehope.hopesvoice.data.MessageVolume
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.RecordedVoice
import com.davidgeorgehope.hopesvoice.data.TYPED_SLUG_PREFIX
import com.davidgeorgehope.hopesvoice.data.TypingSpeakSettings
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.data.WordForms
import com.davidgeorgehope.hopesvoice.data.isTypedSlug
import com.davidgeorgehope.hopesvoice.speech.RecordingSpeaker
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BoardDailyUseTest {
    private fun session(
        prefs: MemoryProfilePreferencesStore = MemoryProfilePreferencesStore(),
        voices: MemoryVoiceStore = MemoryVoiceStore(),
        speaker: RecordingSpeaker = RecordingSpeaker(),
    ): Pair<BoardSession, RecordingSpeaker> {
        val session = BoardSession(
            repository = BundledFixtures.repository(),
            speaker = speaker,
            preferences = prefs,
            voices = voices,
        )
        return session to speaker
    }

    @Test
    fun pickedFormGoesOnTheMessageBarAndKeepsThePicture() = runTest {
        val prefs = MemoryProfilePreferencesStore(ProfilePreferences(messageBar = com.davidgeorgehope.hopesvoice.data.MessageBarSettings(speakOnTap = false)))
        val (session, _) = session(prefs)
        session.loadHome()
        val go = session.state.items.first { it.displayName.equals("go", true) || it.slug.endsWith("go") }
        val card = (go as com.davidgeorgehope.hopesvoice.data.BoardItem.Word).card
        assertTrue(session.wordForms(card).contains("went"))
        session.tapForm(card, "went")
        session.tapForm(card, "go")
        assertEquals(listOf("went", "go"), session.state.strip.chips.map { it.spokenText })
        assertEquals("went", session.state.strip.chips[0].text)
        assertNull(session.state.strip.chips[1].text)
        assertEquals(card.slug, session.state.strip.chips[0].card.slug)
        assertEquals(card.slug, session.state.strip.chips[1].card.slug)
    }

    @Test
    fun aWordOnTheBarChangesFormInPlace() = runTest {
        val prefs = MemoryProfilePreferencesStore(ProfilePreferences(messageBar = com.davidgeorgehope.hopesvoice.data.MessageBarSettings(speakOnTap = false)))
        val (session, _) = session(prefs)
        session.loadHome()
        val i = session.state.items.first { it.displayName == "I" } as com.davidgeorgehope.hopesvoice.data.BoardItem.Word
        // "dog" may not be on the core board; use a noun from fixture if present, else add via form of a guessed noun
        session.tapWord(i.card)
        val help = session.state.items.first { it.displayName.equals("help", true) || it.slug.endsWith("help") } as com.davidgeorgehope.hopesvoice.data.BoardItem.Word
        session.tapWord(help.card)
        session.tapWord(help.card)
        val second = session.state.strip.chips[1]
        // help is a verb, so forms include helping
        assertTrue(session.wordFormsForChip(second).contains("helping"))
        session.changeChipForm(second.id, "helping")
        assertEquals(listOf("I", "helping", help.card.word), session.state.strip.chips.map { it.spokenText })
        assertEquals(second.id, session.state.strip.chips[1].id)
        assertEquals(help.card.slug, session.state.strip.chips[1].card.slug)
        session.changeChipForm(second.id, help.card.word)
        assertNull(session.state.strip.chips[1].text)
        session.addTypedToMessageBar("zebra")
        assertTrue(session.wordFormsForChip(session.state.strip.chips.last()).isEmpty())
        assertTrue(isTypedSlug(session.state.strip.chips.last().card.slug))
        assertTrue(session.state.strip.chips.last().card.slug.startsWith(TYPED_SLUG_PREFIX))
    }

    @Test
    fun verbLadderAndPronounAgreementHonourSettings() = runTest {
        val prefs = MemoryProfilePreferencesStore(ProfilePreferences(messageBar = com.davidgeorgehope.hopesvoice.data.MessageBarSettings(speakOnTap = false)))
        val (session, _) = session(prefs)
        session.loadHome()
        val go = session.state.items.first { it.displayName.equals("go", true) || it.slug.endsWith("go") } as com.davidgeorgehope.hopesvoice.data.BoardItem.Word
        assertTrue(session.wordForms(go.card).contains("will go"))
        assertTrue(session.wordForms(go.card).contains("gone"))
        session.updatePreferences(prefs.read().copy(verbFormLevel = WordForms.VerbLevel.NOW))
        assertEquals(listOf("go", "goes", "going"), session.wordForms(go.card))
        val i = session.state.items.first { it.displayName == "I" } as com.davidgeorgehope.hopesvoice.data.BoardItem.Word
        session.tapWord(i.card)
        assertEquals("I", session.lastPronounOnBar())
        assertEquals("go", session.wordFormLayout(go.card).first().forms.first())
        session.clear()
        // "you" is on the core board
        val you = session.state.items.first { it.displayName.equals("you", true) } as com.davidgeorgehope.hopesvoice.data.BoardItem.Word
        session.tapWord(you.card)
        assertEquals("you", session.lastPronounOnBar())
    }

    @Test
    fun typingAddsWordsAndSpeakUsesPendingVolumeThenResets() = runTest {
        val prefs = MemoryProfilePreferencesStore(
            ProfilePreferences(
                showMessageVolume = true,
                typingSpeak = TypingSpeakSettings(letters = false, words = false, sentences = true, punctuation = false, bigKeys = true),
            ),
        )
        val (session, speaker) = session(prefs)
        session.loadHome()
        session.setPendingVolume(MessageVolume.LOUD)
        session.typeIntoKeyboard("Hi")
        session.typeIntoKeyboard("!")
        assertEquals("Yes!".let { "Hi!" }, session.state.keyboardText)
        assertEquals("Hi!", speaker.spoken.last())
        assertEquals(MessageVolume.LOUD.output, speaker.events.last().volume, 0.0001f)
        // typing cues do not consume the pending level
        assertEquals(MessageVolume.LOUD, session.state.pendingVolume)
        session.speakTyped()
        assertEquals("Hi!", session.state.strip.spokenSentence)
        assertEquals(MessageVolume.NORMAL, session.state.pendingVolume)
        assertTrue(session.state.keyboardText.isEmpty())
        assertFalse(session.state.showKeyboard)
    }

    @Test
    fun recordedVoicePlaysInsteadOfTtsAndCanBeRemoved() = runTest {
        val voices = MemoryVoiceStore()
        val speaker = RecordingSpeaker()
        val (session, _) = session(voices = voices, speaker = speaker)
        session.loadHome()
        val help = session.state.items.first { it.displayName.equals("help", true) || it.slug.endsWith("help") } as com.davidgeorgehope.hopesvoice.data.BoardItem.Word
        val wav = RecordedVoice.silentWav()
        assertTrue(session.setRecordedVoice(help.slug, wav))
        assertTrue(session.hasRecordedVoice(help.slug))
        session.tapWord(help.card)
        assertTrue(speaker.events.last().recording)
        session.clearRecordedVoice(help.slug)
        assertFalse(session.hasRecordedVoice(help.slug))
        session.tapWord(help.card)
        assertFalse(speaker.events.last().recording)
        assertEquals(help.card.word, speaker.events.last().text)
    }

    @Test
    fun pageButtonsSliceATallBoard() = runTest {
        val prefs = MemoryProfilePreferencesStore(
            ProfilePreferences(
                paging = BoardPaging(showButtons = true, scrollByPage = true),
                gridRows = 2,
                gridColumns = 6,
            ),
        )
        val (session, _) = session(prefs)
        session.loadHome()
        assertTrue(session.state.pageCount > 1)
        assertEquals("page 1 of ${session.state.pageCount}", session.state.pageLabel)
        session.setPage(1)
        assertEquals(1, session.state.page)
        assertTrue(session.state.pageLabel.startsWith("page 2 of"))
        session.setPage(99)
        assertEquals(session.state.pageCount - 1, session.state.page)
    }
}
