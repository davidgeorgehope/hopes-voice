package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.CaregiverHelp
import com.davidgeorgehope.hopesvoice.data.ChecklistItem
import com.davidgeorgehope.hopesvoice.data.FileCaregiverHelpStore
import com.davidgeorgehope.hopesvoice.data.HelpHint
import com.davidgeorgehope.hopesvoice.data.HelpTopics
import com.davidgeorgehope.hopesvoice.data.MemoryCaregiverHelpStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.io.path.createTempDirectory

class CaregiverHelpTest {
    @Test
    fun checklistStartsEmptyAndTicksPersist() {
        val file = File(createTempDirectory("hv-help").toFile(), "help.json")
        val store = FileCaregiverHelpStore(file)
        val first = CaregiverHelp(store)
        assertFalse(first.checklistDismissed)
        assertFalse(first.isComplete(ChecklistItem.ADD_WORD))
        first.toggle(ChecklistItem.ADD_WORD)
        first.toggle(ChecklistItem.ADD_PICTURE)
        assertTrue(first.isComplete(ChecklistItem.ADD_WORD))
        first.toggle(ChecklistItem.ADD_WORD)
        assertFalse(first.isComplete(ChecklistItem.ADD_WORD))
        first.mark(ChecklistItem.ADD_WORD)
        first.dismissForGood()

        val second = CaregiverHelp(store)
        assertTrue(second.checklistDismissed)
        assertTrue(second.isComplete(ChecklistItem.ADD_WORD))
        assertTrue(second.isComplete(ChecklistItem.ADD_PICTURE))
        assertFalse(second.allItemsComplete)
    }

    @Test
    fun dismissForGoodStopsOfferingTheChecklist() {
        val help = CaregiverHelp(MemoryCaregiverHelpStore())
        help.offerChecklistIfNeeded(isCaregiver = true, isKidMode = false, force = true)
        assertTrue(help.showingChecklist)
        help.skipForNow()
        assertFalse(help.showingChecklist)
        help.offerChecklistIfNeeded(isCaregiver = true, isKidMode = false, force = true)
        assertFalse(help.showingChecklist)
        help.dismissForGood()
        val again = CaregiverHelp(MemoryCaregiverHelpStore(help.let {
            com.davidgeorgehope.hopesvoice.data.CaregiverHelpState(
                checklistDismissed = true,
                completed = emptySet(),
                suppressedHints = emptySet(),
            )
        }))
        again.offerChecklistIfNeeded(isCaregiver = true, isKidMode = false, force = true)
        assertFalse(again.showingChecklist)
    }

    @Test
    fun checklistIsNeverOfferedInKidMode() {
        val help = CaregiverHelp()
        help.offerChecklistIfNeeded(isCaregiver = false, isKidMode = true, force = true)
        assertFalse(help.showingChecklist)
        help.offerNextHint(isCaregiver = false, isKidMode = true, force = true)
        assertNull(help.activeHint)
    }

    @Test
    fun hintsAreOfferedOnceAndCanBeSuppressed() {
        val help = CaregiverHelp()
        help.offerNextHint(isCaregiver = true, isKidMode = false, force = true)
        assertEquals(HelpHint.WORD_FORMS, help.activeHint)
        help.suppressHint(HelpHint.WORD_FORMS)
        help.offerNextHint(isCaregiver = true, isKidMode = false, force = true)
        assertEquals(HelpHint.HIDE_WORD, help.activeHint)
        help.dismissHint()
        help.offerNextHint(isCaregiver = true, isKidMode = false, force = true)
        assertEquals(HelpHint.SHARE_FOLDER, help.activeHint)
    }

    @Test
    fun helpTopicsCoverTheGettingStartedJobs() {
        assertEquals(listOf("unlock", "hide", "picture", "photo", "backup", "sync"), HelpTopics.ALL.map { it.id })
        for (topic in HelpTopics.ALL) {
            assertEquals("${topic.title} should have 3 short steps", 3, topic.steps.size)
        }
        assertTrue(CaregiverHelp.GETTING_STARTED_URL.contains("getting-started.md"))
        assertNotNull(CaregiverHelp.SUPPORT_URL)
    }
}
