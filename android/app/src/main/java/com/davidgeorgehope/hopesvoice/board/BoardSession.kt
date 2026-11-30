package com.davidgeorgehope.hopesvoice.board

import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.BoardEditor
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardItemKind
import com.davidgeorgehope.hopesvoice.data.BoardOverlayApplier
import com.davidgeorgehope.hopesvoice.data.BoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.BoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.FixtureBoardRepository
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.MessageHistory
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.MessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.ProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.RepeatTapGuard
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
    val isEditing: Boolean = false,
    val canGoBack: Boolean = false,
    val keepMessageHistory: Boolean = true,
    val history: List<MessageHistoryItem> = emptyList(),
    val showHistory: Boolean = false,
    val showSettings: Boolean = false,
    val showEditor: Boolean = false,
    val editor: EditorDraft? = null,
    val holdToSelectSeconds: Double = 0.0,
    val ignoreRepeatSeconds: Double = 0.0,
    val afterWordDefault: AfterWord = AfterWord.STAY,
) {
    val isHome: Boolean get() = folderId == null
    val spokenSentence: String get() = strip.spokenSentence
}

data class EditorDraft(
    val slug: String,
    val isFolder: Boolean,
    val label: String,
    val spoken: String,
    val afterEncoded: String? = null,
    val isLocal: Boolean = false,
)

/**
 * Board + message-bar behavior, independent of Android UI, so unit tests can
 * cover tap-to-speak, Speak / Clear / Backspace, core-word home, and folders.
 */

class BoardSession(
    private val repository: BoardRepository,
    private val speaker: Speaker,
    private val settings: MessageBarSettings = MessageBarSettings.DEFAULT,
    private val preferences: ProfilePreferencesStore = MemoryProfilePreferencesStore(),
    private val overlays: BoardOverlayStore = MemoryBoardOverlayStore(),
    private val history: MessageHistoryStore = MemoryMessageHistoryStore(),
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    var state: BoardUiState = BoardUiState()
        private set

    private var nextChipId: Long = 1
    private val folderStack = mutableListOf<FolderCard>()
    private val repeatGuard = RepeatTapGuard()
    val editor: BoardEditor = BoardEditor(overlays)

    init {
        if (settings != MessageBarSettings.DEFAULT) {
            val current = preferences.read()
            if (current.messageBar != settings) {
                preferences.write(current.copy(messageBar = settings))
            }
        }
    }

    private fun messageBar(): MessageBarSettings = preferences.read().messageBar

    fun setEditing(editing: Boolean) {
        state = state.copy(isEditing = editing)
    }

    fun preferences(): ProfilePreferences = preferences.read()
    fun overlays(): BoardOverlays = overlays.read()
    fun historyItems(): List<MessageHistoryItem> = history.read()

    fun acceptTouch(nowMs: Long = clockMs()): Boolean {
        val wait = preferences.read().touch.resolvedIgnoreRepeatSeconds
        return repeatGuard.accept(nowMs, wait)
    }

    fun updatePreferences(next: ProfilePreferences) {
        preferences.write(next)
        publishPrefs()
    }

    suspend fun loadHome() {
        folderStack.clear()
        state = state.copy(loading = true, error = null)
        try {
            val board = repository.fetchBoard(null)
            val folders = board.items.filter { it.kind == BoardItemKind.FOLDER }.map { it.asFolder() }
            val words = board.items.filter { it.kind == BoardItemKind.WORD }.map { it.asWord() }
            val existing: (String) -> WordCard? = { label ->
                words.firstOrNull { it.word.equals(label, ignoreCase = true) }
            }
            val coreThenFolders = CoreWords.items(existing = existing, folders = folders)
            val coreSlugs = coreThenFolders.take(CoreWords.WORDS.size).map { it.slug }.toSet()
            val items = BoardOverlayApplier.applyHome(
                coreThenFolders = coreThenFolders,
                overlays = overlays.read(),
                coreSlugs = coreSlugs,
                includeHidden = state.isEditing,
            )
            state = state.copy(
                title = "Hope's Voice",
                folderId = null,
                folderName = null,
                items = items,
                loading = false,
                source = currentSource(),
                error = null,
                canGoBack = false,
            )
            publishPrefs()
        } catch (error: Exception) {
            state = state.copy(loading = false, error = error.message ?: "Could not load the board.")
        }
    }

    suspend fun openFolder(folder: FolderCard) {
        val idx = folderStack.indexOfFirst { it.slug == folder.slug }
        if (idx >= 0) {
            while (folderStack.size > idx + 1) folderStack.removeAt(folderStack.lastIndex)
        } else {
            folderStack.add(resolvedFolder(folder))
        }
        loadOpenFolder()
    }

    suspend fun goBack() {
        if (folderStack.isEmpty()) return
        folderStack.removeAt(folderStack.lastIndex)
        if (folderStack.isEmpty()) loadHome() else loadOpenFolder()
    }

    suspend fun goHome() {
        loadHome()
    }

    suspend fun applyAfterWord(slug: String) {
        val follow = overlays.read().followUp(slug).after
        val dest = follow ?: preferences.read().touch.afterWord
        applyDestination(dest)
    }

    suspend fun applyHoldAfterWord(slug: String): Boolean {
        val dest = overlays.read().followUp(slug).onHold ?: return false
        applyDestination(dest)
        return true
    }

    private suspend fun applyDestination(dest: AfterWord) {
        when (dest.kind) {
            com.davidgeorgehope.hopesvoice.data.AfterWordKind.STAY -> return
            com.davidgeorgehope.hopesvoice.data.AfterWordKind.HOME -> goHome()
            com.davidgeorgehope.hopesvoice.data.AfterWordKind.BACK -> goBack()
            com.davidgeorgehope.hopesvoice.data.AfterWordKind.FOLDER -> {
                val id = dest.folderId?.trim().orEmpty()
                if (id.isEmpty()) return
                val folder = findFolder(id) ?: FolderCard(slug = id, name = id)
                openFolder(folder)
            }
        }
    }

    fun tap(item: BoardItem) {
        when (item) {
            is BoardItem.Word -> tapWord(item.card)
            is BoardItem.Folder -> Unit
        }
    }

    fun tapWord(card: WordCard) {
        val overlays = overlays.read()
        val spoken = overlays.spokenFor(card.slug, card.word)
        val id = nextChipId++
        val custom = spoken.takeIf { it != card.word }
        state = state.copy(strip = state.strip.append(card, text = custom, id = id))
        if (messageBar().speakOnTap) {
            speakText(spoken)
        }
    }

    fun speakBar() {
        val sentence = state.strip.spokenSentence
        if (sentence.isBlank()) return
        speakText(sentence)
        recordSpokenMessage()
        if (messageBar().clearAfterSpeak) {
            state = state.copy(strip = state.strip.clear())
        }
    }

    fun tapBar() {
        if (messageBar().speakOnBarTap) speakBar()
    }

    fun backspace() {
        state = state.copy(strip = state.strip.backspace())
    }

    fun clear() {
        state = state.copy(strip = state.strip.clear())
        speaker.stop()
    }

    fun recordSpokenMessage() {
        val prefs = preferences.read()
        val parts = state.strip.chips.map { chip ->
            MessageHistoryItem.Part(slug = chip.card.slug, text = chip.spokenText)
        }.filter { it.text.isNotEmpty() }
        if (!prefs.keepMessageHistory || parts.isEmpty()) return
        val next = listOf(
            MessageHistoryItem(spokenAtMs = clockMs(), parts = parts),
        ) + history.read()
        history.write(next)
        publishPrefs()
    }

    fun clearHistory() {
        history.write(emptyList())
        publishPrefs()
    }

    fun replayHistory(item: MessageHistoryItem, speak: Boolean = true) {
        var strip = SentenceStrip()
        for (part in item.parts) {
            if (part.text.isEmpty()) continue
            val card = wordCardFor(part.slug, part.text)
            val id = nextChipId++
            val custom = part.text.takeIf { it != card.word }
            strip = strip.append(card, text = custom, id = id)
        }
        state = state.copy(strip = strip)
        if (speak && strip.spokenSentence.isNotBlank()) {
            speakText(strip.spokenSentence)
            recordSpokenMessage()
        }
    }

    suspend fun reloadVisibleBoard() {
        if (folderStack.isEmpty()) loadHome() else loadOpenFolder()
    }

    fun draftFor(item: BoardItem): EditorDraft {
        val overlays = overlays.read()
        val isLocal = overlays.addedWords.any { it.slug == item.slug } ||
            overlays.addedFolders.any { it.slug == item.slug }
        return EditorDraft(
            slug = item.slug,
            isFolder = item is BoardItem.Folder,
            label = overlays.labelFor(item.slug, item.displayName),
            spoken = if (item is BoardItem.Word) overlays.spokenFor(item.slug, item.card.word) else "",
            afterEncoded = overlays.followUp(item.slug).after?.encode(),
            isLocal = isLocal,
        )
    }

    private suspend fun loadOpenFolder() {
        val folder = folderStack.last()
        state = state.copy(loading = true, error = null)
        try {
            val board = try {
                repository.fetchBoard(folder.slug)
            } catch (_: Exception) {
                null
            }
            val fetched = board?.items?.map { item ->
                if (item.kind == BoardItemKind.FOLDER) BoardItem.Folder(item.asFolder())
                else BoardItem.Word(item.asWord())
            }.orEmpty()
            val items = BoardOverlayApplier.apply(
                items = fetched,
                folderId = folder.slug,
                overlays = overlays.read(),
                includeHidden = state.isEditing,
            )
            state = state.copy(
                title = overlays.read().labelFor(folder.slug, folder.name),
                folderId = folder.slug,
                folderName = overlays.read().labelFor(folder.slug, folder.name),
                items = items,
                loading = false,
                source = if (board != null) currentSource() else state.source,
                error = null,
                canGoBack = folderStack.isNotEmpty(),
            )
            publishPrefs()
        } catch (error: Exception) {
            state = state.copy(loading = false, error = error.message ?: "Could not open that folder.")
        }
    }

    private fun resolvedFolder(folder: FolderCard): FolderCard {
        val added = overlays.read().addedFolders.firstOrNull { it.slug == folder.slug }
        return added?.asCard() ?: folder.copy(name = overlays.read().labelFor(folder.slug, folder.name))
    }

    private fun findFolder(id: String): FolderCard? {
        overlays.read().addedFolders.firstOrNull { it.slug == id }?.let { return it.asCard() }
        state.items.filterIsInstance<BoardItem.Folder>().firstOrNull { it.slug == id }?.let { return it.folder }
        folderStack.firstOrNull { it.slug == id }?.let { return it }
        return null
    }

    private fun wordCardFor(slug: String, fallback: String): WordCard {
        state.strip.chips.firstOrNull { it.card.slug == slug }?.let { return it.card }
        state.items.filterIsInstance<BoardItem.Word>().firstOrNull { it.slug == slug }?.let { return it.card }
        overlays.read().addedWords.firstOrNull { it.slug == slug }?.let { return it.asCard() }
        return WordCard(word = fallback, slug = slug, imageUrl = "", audioUrl = "")
    }

    private fun publishPrefs() {
        val prefs = preferences.read()
        state = state.copy(
            keepMessageHistory = prefs.keepMessageHistory,
            history = history.read(),
            holdToSelectSeconds = prefs.touch.resolvedHoldToSelectSeconds,
            ignoreRepeatSeconds = prefs.touch.resolvedIgnoreRepeatSeconds,
            afterWordDefault = prefs.touch.afterWord,
            canGoBack = folderStack.isNotEmpty(),
        )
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
