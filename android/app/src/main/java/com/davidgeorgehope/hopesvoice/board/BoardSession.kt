package com.davidgeorgehope.hopesvoice.board

import com.davidgeorgehope.hopesvoice.caregiver.KidProfile

import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardItemKind
import com.davidgeorgehope.hopesvoice.data.BoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.FixtureBoardRepository
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.SentenceStrip
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.speech.Speaker

data class ProfileRow(
    val id: String,
    val name: String,
    val active: Boolean,
)

data class BoardUiState(
    val title: String = "Hope's Voice",
    val folderId: String? = null,
    val folderName: String? = null,
    val items: List<BoardItem> = emptyList(),
    val strip: SentenceStrip = SentenceStrip(),
    val loading: Boolean = false,
    val source: BoardSource = BoardSource.FIXTURE,
    val error: String? = null,
    val lastSpoken: String? = null,
    /** Absolute paths of cached button pictures, keyed by the original slug. */
    val imagePaths: Map<String, String> = emptyMap(),
    val isCaregiver: Boolean = false,
    val awaitingPIN: Boolean = false,
    val settingPIN: Boolean = false,
    val pinMessage: String? = null,
    val hasPIN: Boolean = false,
    val profiles: List<ProfileRow> = emptyList(),
    val activeProfileId: String = KidProfile.CHILD1_ID,
    val activeProfileName: String = "Child 1",
    val showProfiles: Boolean = false,
) {
    val isHome: Boolean get() = folderId == null
    val spokenSentence: String get() = strip.spokenSentence
}

/**
 * Board + message-bar behavior, independent of Android UI, so unit tests can
 * cover tap-to-speak, Speak / Clear / Backspace, core-word home, and folders.
 */

class BoardSession(
    private val repository: BoardRepository,
    private val speaker: Speaker,
    private val settings: MessageBarSettings = MessageBarSettings.DEFAULT,
) {
    var state: BoardUiState = BoardUiState()
        private set

    private var nextChipId: Long = 1

    suspend fun loadHome() {
        state = state.copy(loading = true, error = null)
        try {
            val board = repository.fetchBoard(null)
            val folders = board.items.filter { it.kind == BoardItemKind.FOLDER }.map { it.asFolder() }
            val words = board.items.filter { it.kind == BoardItemKind.WORD }.map { it.asWord() }
            val existing: (String) -> WordCard? = { label ->
                words.firstOrNull { it.word.equals(label, ignoreCase = true) }
            }
            state = state.copy(
                title = "Hope's Voice",
                folderId = null,
                folderName = null,
                items = CoreWords.items(existing = existing, folders = folders),
                loading = false,
                source = currentSource(),
                error = null,
            )
        } catch (error: Exception) {
            state = state.copy(loading = false, error = error.message ?: "Could not load the board.")
        }
    }

    suspend fun openFolder(folder: FolderCard) {
        state = state.copy(loading = true, error = null)
        try {
            val board = repository.fetchBoard(folder.slug)
            val items = board.items.map { item ->
                if (item.kind == BoardItemKind.FOLDER) BoardItem.Folder(item.asFolder())
                else BoardItem.Word(item.asWord())
            }
            state = state.copy(
                title = folder.name,
                folderId = folder.slug,
                folderName = folder.name,
                items = items,
                loading = false,
                source = currentSource(),
                error = null,
            )
        } catch (error: Exception) {
            state = state.copy(loading = false, error = error.message ?: "Could not open that folder.")
        }
    }

    suspend fun goHome() {
        loadHome()
    }

    fun tap(item: BoardItem) {
        when (item) {
            is BoardItem.Word -> tapWord(item.card)
            is BoardItem.Folder -> {
                // Folder navigation is async; callers should use openFolder.
            }
        }
    }

    fun tapWord(card: WordCard) {
        val id = nextChipId++
        state = state.copy(strip = state.strip.append(card, id = id))
        if (settings.speakOnTap) {
            speakText(card.word)
        }
    }

    fun speakBar() {
        val sentence = state.strip.spokenSentence
        if (sentence.isBlank()) return
        speakText(sentence)
        if (settings.clearAfterSpeak) {
            state = state.copy(strip = state.strip.clear())
        }
    }

    fun tapBar() {
        if (settings.speakOnBarTap) speakBar()
    }

    fun backspace() {
        state = state.copy(strip = state.strip.backspace())
    }

    fun clear() {
        state = state.copy(strip = state.strip.clear())
        speaker.stop()
    }

    private fun speakText(text: String) {
        speaker.speak(text)
        state = state.copy(lastSpoken = text)
    }

    private fun currentSource(): BoardSource {
        (repository as? FallbackBoardRepository)?.lastSource?.let { return it }
        return if (repository is FixtureBoardRepository) BoardSource.FIXTURE else BoardSource.API
    }
}
