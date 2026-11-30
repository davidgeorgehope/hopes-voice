package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.WordClass
import com.davidgeorgehope.hopesvoice.data.WordForms
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WordFormsTest {
    @Test
    fun thingsGetPlurals() {
        assertEquals(listOf("car", "cars"), WordForms.forms("car", WordClass.NOUN))
        assertEquals(listOf("box", "boxes"), WordForms.forms("box", WordClass.NOUN))
        assertEquals(listOf("puppy", "puppies"), WordForms.forms("puppy", WordClass.NOUN))
        assertEquals(listOf("toy", "toys"), WordForms.forms("toy", WordClass.NOUN))
        assertEquals(listOf("child", "children"), WordForms.forms("child", WordClass.NOUN))
        assertEquals(listOf("sheep"), WordForms.forms("sheep", WordClass.NOUN))
    }

    @Test
    fun actionsGetTenses() {
        assertEquals(listOf("go", "goes", "going", "went", "gone"), WordForms.forms("go", WordClass.VERB))
        assertEquals(listOf("eat", "eats", "eating", "ate", "eaten"), WordForms.forms("eat", WordClass.VERB))
        assertEquals(listOf("stop", "stops", "stopping", "stopped"), WordForms.forms("stop", WordClass.VERB))
        assertEquals(listOf("like", "likes", "liking", "liked"), WordForms.forms("like", WordClass.VERB))
        assertEquals(listOf("play", "plays", "playing", "played"), WordForms.forms("play", WordClass.VERB))
        assertEquals(listOf("cry", "cries", "crying", "cried"), WordForms.forms("cry", WordClass.VERB))
        assertEquals(listOf("help", "helps", "helping", "helped"), WordForms.forms("help", WordClass.VERB))
        assertEquals(listOf("want", "wants", "wanting", "wanted"), WordForms.forms("want", WordClass.VERB))
    }

    @Test
    fun describingWordsGetComparisons() {
        assertEquals(listOf("big", "bigger", "biggest"), WordForms.forms("big", WordClass.ADJECTIVE))
        assertEquals(listOf("happy", "happier", "happiest"), WordForms.forms("happy", WordClass.ADJECTIVE))
        assertEquals(listOf("good", "better", "best"), WordForms.forms("good", WordClass.ADJECTIVE))
        assertEquals(listOf("nice", "nicer", "nicest"), WordForms.forms("nice", WordClass.ADJECTIVE))
        assertEquals(listOf("beautiful"), WordForms.forms("beautiful", WordClass.ADJECTIVE))
    }

    @Test
    fun pronounsOfferTheirFamily() {
        assertEquals(listOf("I", "me", "my", "mine", "myself"), WordForms.forms("I"))
        assertEquals(listOf("she", "her", "hers", "herself"), WordForms.forms("she"))
        assertEquals("them", WordForms.forms("them").first())
    }

    @Test
    fun baseKeepsItsSpellingAndPhrasesAreLeftAlone() {
        assertEquals(listOf("Dog", "dogs"), WordForms.forms("Dog", WordClass.NOUN))
        assertEquals(listOf("ice cream"), WordForms.forms("ice cream", WordClass.NOUN))
        assertEquals(listOf("hello"), WordForms.forms("hello", WordClass.SOCIAL))
    }

    @Test
    fun verbLadderAddsOneTimeAtATime() {
        assertEquals(listOf("go", "goes", "going"), WordForms.visibleForms("go", WordClass.VERB, verbLevel = WordForms.VerbLevel.NOW))
        assertEquals(listOf("go", "goes", "going", "went"), WordForms.visibleForms("go", WordClass.VERB, verbLevel = WordForms.VerbLevel.DID))
        assertEquals(listOf("go", "goes", "going", "went", "will go"), WordForms.visibleForms("go", WordClass.VERB, verbLevel = WordForms.VerbLevel.WILL))
        assertEquals(listOf("go", "goes", "going", "went", "will go", "gone"), WordForms.visibleForms("go", WordClass.VERB, verbLevel = WordForms.VerbLevel.MORE))
    }

    @Test
    fun kindSwitchesHideAFamily() {
        val noNouns = WordForms.Kinds(nouns = false)
        assertEquals(listOf("car"), WordForms.visibleForms("car", WordClass.NOUN, kinds = noNouns))
        val noVerbs = WordForms.Kinds(verbs = false)
        assertEquals(listOf("go"), WordForms.visibleForms("go", WordClass.VERB, kinds = noVerbs))
        val noPronouns = WordForms.Kinds(pronouns = false)
        assertEquals(listOf("I"), WordForms.visibleForms("I", kinds = noPronouns))
        val noAdj = WordForms.Kinds(adjectives = false)
        assertEquals(listOf("big"), WordForms.visibleForms("big", WordClass.ADJECTIVE, kinds = noAdj))
    }

    @Test
    fun verbFormAgreesWithAPronounOnTheBar() {
        assertEquals("go", WordForms.agreeingPresent("go", "I"))
        assertEquals("go", WordForms.agreeingPresent("go", "we"))
        assertEquals("goes", WordForms.agreeingPresent("go", "he"))
        assertEquals("goes", WordForms.agreeingPresent("go", "she"))
        val now = WordForms.layout("go", WordClass.VERB, verbLevel = WordForms.VerbLevel.NOW, agreeingPronoun = "he").first().forms
        assertEquals(listOf("goes", "go", "going"), now)
        assertTrue(WordForms.isPronoun("I"))
        assertFalse(WordForms.isPronoun("go"))
    }
}
