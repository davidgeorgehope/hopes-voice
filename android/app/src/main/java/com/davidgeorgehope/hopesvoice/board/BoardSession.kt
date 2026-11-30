package com.davidgeorgehope.hopesvoice.board

import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.AppliedFolderShare
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardEditor
import com.davidgeorgehope.hopesvoice.data.BoardFinder
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.BoardImportDocument
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardItemKind
import com.davidgeorgehope.hopesvoice.data.BoardOverlayApplier
import com.davidgeorgehope.hopesvoice.data.BoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.BoardOverlays
import com.davidgeorgehope.hopesvoice.data.BoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardSlot
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.data.ButtonDisplay
import com.davidgeorgehope.hopesvoice.data.CellStyle
import com.davidgeorgehope.hopesvoice.data.ColorSettings
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.FixtureBoardRepository
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.FolderShare
import com.davidgeorgehope.hopesvoice.data.FolderShareException
import com.davidgeorgehope.hopesvoice.data.FolderShareIO
import com.davidgeorgehope.hopesvoice.data.ImportedBoard
import com.davidgeorgehope.hopesvoice.data.ImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.MemoryMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.MessageHistory
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.MessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.data.ProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.RepeatTapGuard
import com.davidgeorgehope.hopesvoice.data.SearchGuide
import com.davidgeorgehope.hopesvoice.data.SearchHit
import com.davidgeorgehope.hopesvoice.data.SearchableFolder
import com.davidgeorgehope.hopesvoice.data.SearchableWord
import com.davidgeorgehope.hopesvoice.data.ShareCard
import com.davidgeorgehope.hopesvoice.data.ShareFolder
import com.davidgeorgehope.hopesvoice.data.SentenceStrip
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.speech.Speaker
import java.io.File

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
    val slots: List<BoardSlot> = emptyList(),
    val gridRows: Int = 6,
    val gridCols: Int = 6,
    val usesImportedBoard: Boolean = false,
    val colors: ColorSettings = ColorSettings.DEFAULT,
    val display: ButtonDisplay = ButtonDisplay.DEFAULT,
    val styles: Map<String, CellStyle> = emptyMap(),
    val childCanSearch: Boolean = false,
    val showSearch: Boolean = false,
    val searchQuery: String = "",
    val searchHits: List<SearchHit> = emptyList(),
    val searchGuide: SearchGuide? = null,
    val recentSearches: List<String> = emptyList(),
    val highlightId: String? = null,
    val importError: String? = null,
) {
    val isHome: Boolean get() = folderId == null
    val spokenSentence: String get() = strip.spokenSentence
    val canSearch: Boolean get() = childCanSearch || isCaregiver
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
    private val imported: ImportedBoardStore = MemoryImportedBoardStore(),
    private val assetStore: AssetStore? = null,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    var state: BoardUiState = BoardUiState()
        private set

    private var nextChipId: Long = 1
    private val folderStack = mutableListOf<FolderCard>()
    private val repeatGuard = RepeatTapGuard()
    val editor: BoardEditor = BoardEditor(overlays)
    private val knownFolders = LinkedHashMap<String, SearchableFolder>()
    private val knownWords = LinkedHashMap<String, SearchableWord>()
    private val actions = mutableMapOf<String, String>()
    private val folderAddsToMessage = mutableSetOf<String>()
    private val folderContents = LinkedHashMap<String, List<BoardItem>>()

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
        val document = imported.read()
        if (document != null) {
            presentImported(document, document.profile.homeBoard, isHome = true)
            advanceGuideIfNeeded("folderHome")
            return
        }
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
            indexItems(folderId = null, items = items)
            folderContents[""] = items
            state = state.copy(
                title = "Hope's Voice",
                folderId = null,
                folderName = null,
                items = items,
                loading = false,
                source = currentSource(),
                error = null,
                canGoBack = false,
                slots = emptyList(),
                gridRows = 6,
                gridCols = 6,
                usesImportedBoard = false,
                styles = stylesFor(items),
            )
            publishPrefs()
            advanceGuideIfNeeded("folderHome")
        } catch (error: Exception) {
            state = state.copy(loading = false, error = error.message ?: "Could not load the board.")
        }
    }

    suspend fun openFolder(folder: FolderCard) {
        val openId = folder.targetId ?: folder.slug
        val opening = if (openId == folder.slug) folder else folder.copy(slug = openId, targetId = openId)
        val idx = folderStack.indexOfFirst { it.slug == opening.slug }
        if (idx >= 0) {
            while (folderStack.size > idx + 1) folderStack.removeAt(folderStack.lastIndex)
        } else {
            folderStack.add(resolvedFolder(opening))
        }
        loadOpenFolder()
        advanceGuideIfNeeded(highlightId = "folder:${opening.slug}")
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
        val action = actions[item.slug]
        if (action != null) {
            performAction(action)
            return
        }
        when (item) {
            is BoardItem.Word -> tapWord(item.card)
            is BoardItem.Folder -> {
                if (item.slug in folderAddsToMessage) {
                    tapWord(WordCard(word = item.displayName, slug = item.slug, imageUrl = item.imageUrl.orEmpty()))
                }
            }
        }
    }

    fun actionFor(slug: String): String? = actions[slug]

    fun performAction(action: String) {
        when (action) {
            "clear" -> clear()
            "delete-last" -> backspace()
            "speak-bar" -> speakBar()
            "home", "back" -> Unit // navigation is applied by the caller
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
        advanceGuideIfNeeded(highlightId = card.slug)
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
        val document = imported.read()
        if (document != null && document.boards.any { it.id == folder.slug }) {
            presentImported(document, folder.slug, isHome = false)
            return
        }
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
            indexItems(folderId = folder.slug, items = items)
            folderContents[folder.slug] = items
            state = state.copy(
                title = overlays.read().labelFor(folder.slug, folder.name),
                folderId = folder.slug,
                folderName = overlays.read().labelFor(folder.slug, folder.name),
                items = items,
                loading = false,
                source = if (board != null) currentSource() else state.source,
                error = null,
                canGoBack = folderStack.isNotEmpty(),
                slots = emptyList(),
                usesImportedBoard = document != null,
                styles = stylesFor(items),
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
            colors = prefs.colors,
            display = prefs.display,
            childCanSearch = prefs.childCanSearch,
            recentSearches = prefs.recentSearches,
            highlightId = state.searchGuide?.next?.highlightId,
        )
        if (state.slots.isEmpty()) {
            state = state.copy(styles = stylesFor(state.items))
        }
    }

    private fun speakText(text: String) {
        speaker.speak(text)
        state = state.copy(lastSpoken = text)
    }

    private fun currentSource(): BoardSource {
        (repository as? FallbackBoardRepository)?.lastSource?.let { return it }
        return if (repository is FixtureBoardRepository) BoardSource.FIXTURE else BoardSource.API
    }

    fun importedDocument(): BoardImportDocument? = imported.read()

    fun importBoard(document: BoardImportDocument, sidecarDir: File? = null) {
        val report = BoardImport.validate(document)
        if (!report.isValid) {
            state = state.copy(importError = report.errors.joinToString("\n"))
            throw com.davidgeorgehope.hopesvoice.data.BoardImportException(report.errors)
        }
        imported.write(document)
        val current = preferences.read()
        preferences.write(
            current.copy(
                colors = ImportedBoard.colorSettings(document.profile),
                display = current.display.copy(
                    wordAbovePicture = ImportedBoard.buttonDisplay(document.profile).wordAbovePicture,
                ),
                messageBar = ImportedBoard.messageBar(document.profile),
                touch = current.touch.copy(afterWord = ImportedBoard.afterWord(document.profile)),
            ),
        )
        if (sidecarDir != null && assetStore != null) {
            ImportedBoard.copySidecarImages(document, sidecarDir, assetStore)
        }
        indexImported(document)
        state = state.copy(importError = null)
    }

    fun clearImport() {
        imported.delete()
        state = state.copy(usesImportedBoard = false, slots = emptyList(), importError = null)
    }

    fun exportBoard(): BoardImportDocument {
        imported.read()?.let { return it }
        val prefs = preferences.read()
        val homeItems = folderContents[""] ?: state.items
        val folders = folderContents.filterKeys { it.isNotEmpty() }
        return ImportedBoard.exportDefault(
            homeItems = homeItems,
            folders = folders,
            displayName = state.activeProfileName,
            colors = prefs.colors,
            display = prefs.display,
            messageBar = prefs.messageBar,
            afterWord = prefs.touch.afterWord,
        )
    }

    fun importFolderShare(share: FolderShare): AppliedFolderShare {
        val existing = buildSet {
            addAll(overlays.read().addedWords.map { it.slug })
            addAll(overlays.read().addedFolders.map { it.slug })
            addAll(state.items.map { it.slug })
            addAll(knownWords.keys)
            addAll(knownFolders.keys)
        }
        val applied = FolderShareIO.applyAdditive(share, existing)
        editor.applyShare(applied)
        val store = assetStore
        if (store != null) {
            for ((slug, bytes) in applied.pictures) {
                store.writeImage(slug, bytes)
            }
        }
        indexOverlays()
        return applied
    }

    fun exportFolderShare(
        folderId: String,
        includeFamilyPhotos: Boolean = true,
        includeAppPictures: Boolean = true,
    ): FolderShare {
        val overlays = overlays.read()
        val folders = collectShareFolders(folderId)
        if (folders.isEmpty()) throw FolderShareException.FolderNotFound
        val cards = collectShareCards(folders.map { it.id }.toSet())
        val images = mutableMapOf<String, ByteArray>()
        val store = assetStore
        if (store != null) {
            for (folder in folders) store.readImage(folder.id)?.let { images[folder.id] = it }
            for (card in cards) store.readImage(card.slug)?.let { images[card.slug] = it }
        }
        return FolderShareIO.make(
            folderName = folders.first().name,
            folders = folders,
            cards = cards,
            images = images,
            includeFamilyPhotos = includeFamilyPhotos,
            includeAppPictures = includeAppPictures,
        )
    }

    fun search(query: String): List<SearchHit> {
        indexOverlays()
        val overlays = overlays.read()
        val hits = BoardFinder.hits(
            query = query,
            words = knownWords.values.toList(),
            folders = knownFolders.values.toList(),
            hidden = overlays.hidden + overlays.deleted,
            label = { id, fallback -> overlays.labelFor(id, fallback) },
        )
        state = state.copy(searchQuery = query, searchHits = hits, showSearch = true)
        return hits
    }

    fun recordSearch(query: String) {
        val prefs = preferences.read()
        val next = BoardFinder.recordRecent(query, prefs.recentSearches)
        preferences.write(prefs.copy(recentSearches = next))
        publishPrefs()
    }

    fun startGuide(hit: SearchHit) {
        recordSearch(hit.label)
        val currentPath = folderStack.map { it.slug }
        val steps = BoardFinder.guideSteps(hit, currentPath)
        val guide = SearchGuide(targetLabel = hit.label, steps = steps)
        state = state.copy(
            searchGuide = guide,
            showSearch = false,
            highlightId = guide.next?.highlightId,
        )
    }

    fun cancelGuide() {
        state = state.copy(searchGuide = null, highlightId = null)
    }

    fun setShowSearch(show: Boolean) {
        state = state.copy(showSearch = show, searchHits = if (show) state.searchHits else emptyList())
    }

    private fun advanceGuideIfNeeded(highlightId: String) {
        val guide = state.searchGuide ?: return
        val next = guide.next ?: return
        if (next.highlightId != highlightId) return
        val advanced = guide.advanced()
        state = state.copy(
            searchGuide = if (advanced.isFinished) null else advanced,
            highlightId = advanced.next?.highlightId,
        )
    }

    private suspend fun presentImported(document: BoardImportDocument, boardId: String, isHome: Boolean) {
        val prefs = preferences.read()
        val colors = prefs.colors
        val includeHidden = state.isEditing
        val layout = ImportedBoard.layout(document, boardId, colors, includeHidden = includeHidden)
        if (layout == null) {
            state = state.copy(loading = false, error = "That board is missing from the imported file.")
            return
        }
        val extras = extrasForImported(boardId)
        val slots = placeExtras(layout.slots, extras, colors, layout.cols)
        val rows = if (slots.isEmpty()) layout.rows else maxOf(layout.rows, slots.maxOf { it.row } + 1)
        val items = slots.mapNotNull { if (it.hidden && !includeHidden) null else it.item }
        actions.clear()
        folderAddsToMessage.clear()
        val board = document.boards.first { it.id == boardId }
        for (cell in board.cells) {
            if (cell.type == "action" && cell.action != null) actions[cell.id] = cell.action
            if (cell.type == "folder" && BoardImport.folderAddsToMessage(cell, document.profile.folderBehavior)) {
                folderAddsToMessage.add(cell.id)
            }
        }
        indexImported(document)
        indexItems(folderId = if (isHome) null else boardId, items = items)
        folderContents[boardId] = items
        if (isHome) folderContents[""] = items
        val title = if (isHome) "Hope's Voice" else overlays.read().labelFor(boardId, layout.title)
        state = state.copy(
            title = title,
            folderId = if (isHome) null else boardId,
            folderName = if (isHome) null else title,
            items = items,
            loading = false,
            source = BoardSource.IMPORTED,
            error = null,
            canGoBack = folderStack.isNotEmpty(),
            slots = slots,
            gridRows = rows,
            gridCols = layout.cols,
            usesImportedBoard = true,
            styles = slots.mapNotNull { slot -> slot.item?.slug?.let { it to slot.style } }.toMap(),
        )
        publishPrefs()
    }

    private fun extrasForImported(boardId: String): List<BoardItem> {
        val parent = if (imported.read()?.profile?.homeBoard == boardId) null else boardId
        return BoardOverlayApplier.apply(
            items = emptyList(),
            folderId = parent,
            overlays = overlays.read(),
            includeHidden = state.isEditing,
        )
    }

    private fun placeExtras(
        slots: List<BoardSlot>,
        extras: List<BoardItem>,
        colors: ColorSettings,
        cols: Int,
    ): List<BoardSlot> {
        if (extras.isEmpty()) return slots
        val used = slots.mapNotNull { it.item?.slug }.toSet()
        val remaining = extras.filter { it.slug !in used }.toMutableList()
        if (remaining.isEmpty()) return slots
        val next = slots.toMutableList()
        for (i in next.indices) {
            if (remaining.isEmpty()) break
            val slot = next[i]
            if (slot.item == null && !slot.hidden) {
                val item = remaining.removeAt(0)
                next[i] = slot.copy(item = item, style = colors.styleFor(item.slug, item.displayName, isWord = item is BoardItem.Word))
            }
        }
        var row = if (next.isEmpty()) 0 else next.maxOf { it.row }
        var col = if (next.isEmpty()) 0 else next.filter { it.row == row }.maxOf { it.col } + 1
        if (col >= cols) {
            row += 1
            col = 0
        }
        while (remaining.isNotEmpty()) {
            val item = remaining.removeAt(0)
            next += BoardSlot(
                row = row,
                col = col,
                item = item,
                style = colors.styleFor(item.slug, item.displayName, isWord = item is BoardItem.Word),
            )
            col += 1
            if (col >= cols) {
                col = 0
                row += 1
            }
        }
        return next
    }

    private fun stylesFor(items: List<BoardItem>): Map<String, CellStyle> {
        val colors = preferences.read().colors
        return items.associate { item ->
            item.slug to colors.styleFor(item.slug, item.displayName, isWord = item is BoardItem.Word)
        }
    }

    private fun indexItems(folderId: String?, items: List<BoardItem>) {
        for (item in items) {
            when (item) {
                is BoardItem.Word -> knownWords[item.slug] = SearchableWord(slug = item.slug, word = item.displayName, folderId = folderId)
                is BoardItem.Folder -> knownFolders[item.slug] = SearchableFolder(
                    id = item.folder.targetId ?: item.slug,
                    name = item.displayName,
                    parentId = folderId,
                    canonical = item.folder.targetId.isNullOrBlank() || item.folder.targetId == item.slug,
                )
            }
        }
        indexOverlays()
    }

    private fun indexImported(document: BoardImportDocument) {
        val home = document.profile.homeBoard
        for (board in document.boards) {
            val parent = if (board.id == home) null else board.id
            if (board.id != home) {
                knownFolders[board.id] = SearchableFolder(id = board.id, name = board.title, parentId = parentOf(document, board.id))
            }
            for (cell in board.cells) {
                when (cell.type) {
                    "word" -> knownWords[cell.id] = SearchableWord(slug = cell.id, word = cell.label, folderId = if (board.id == home) null else board.id)
                    "folder" -> knownFolders[cell.id] = SearchableFolder(
                        id = cell.target ?: cell.id,
                        name = cell.label,
                        parentId = if (board.id == home) null else board.id,
                        canonical = cell.target.isNullOrBlank() || cell.target == cell.id,
                    )
                    else -> Unit
                }
            }
        }
    }

    private fun parentOf(document: BoardImportDocument, boardId: String): String? {
        val home = document.profile.homeBoard
        for (board in document.boards) {
            for (cell in board.cells) {
                if (cell.type == "folder" && cell.target == boardId) {
                    return if (board.id == home) null else board.id
                }
            }
        }
        return if (boardId == home) null else home
    }

    private fun indexOverlays() {
        val overlays = overlays.read()
        for (folder in overlays.addedFolders) {
            knownFolders[folder.slug] = SearchableFolder(id = folder.slug, name = folder.name, parentId = folder.parentId)
        }
        for (word in overlays.addedWords) {
            knownWords[word.slug] = SearchableWord(slug = word.slug, word = word.word, folderId = word.folderId)
        }
    }

    private fun collectShareFolders(rootId: String): List<ShareFolder> {
        val overlays = overlays.read()
        val names = mutableMapOf<String, String>()
        knownFolders[rootId]?.let { names[it.id] = it.name }
        overlays.addedFolders.forEach { names[it.slug] = it.name }
        state.items.filterIsInstance<BoardItem.Folder>().forEach { names[it.slug] = it.displayName }
        val children = LinkedHashMap<String, MutableList<String>>()
        val members = LinkedHashMap<String, MutableList<String>>()
        fun addChild(parent: String?, child: String) {
            val key = parent ?: ""
            children.getOrPut(key) { mutableListOf() }.add(child)
        }
        knownFolders.values.forEach { addChild(it.parentId, it.id) }
        overlays.addedFolders.forEach { addChild(it.parentId, it.slug) }
        knownWords.values.forEach { word ->
            val key = word.folderId ?: ""
            members.getOrPut(key) { mutableListOf() }.add(word.slug)
        }
        overlays.addedWords.forEach { word ->
            val key = word.folderId ?: ""
            members.getOrPut(key) { mutableListOf() }.add(word.slug)
        }
        val out = ArrayList<ShareFolder>()
        val seen = mutableSetOf<String>()
        fun walk(id: String, parent: String?) {
            if (!seen.add(id)) return
            val name = names[id] ?: id
            out += ShareFolder(
                id = id,
                name = name,
                parentId = parent,
                memberSlugs = members[id].orEmpty().distinct(),
            )
            for (child in children[id].orEmpty().distinct()) walk(child, id)
        }
        walk(rootId, null)
        return out
    }

    private fun collectShareCards(folderIds: Set<String>): List<ShareCard> {
        val overlays = overlays.read()
        val out = LinkedHashMap<String, ShareCard>()
        for (word in knownWords.values) {
            if ((word.folderId ?: "") in folderIds || word.folderId in folderIds) {
                out[word.slug] = ShareCard(word = word.word, slug = word.slug)
            }
        }
        for (word in overlays.addedWords) {
            if (word.folderId in folderIds) {
                out[word.slug] = ShareCard(word = word.word, slug = word.slug, imageURL = word.imageUrl, audioURL = word.audioUrl)
            }
        }
        for ((id, items) in folderContents) {
            if (id !in folderIds) continue
            for (item in items.filterIsInstance<BoardItem.Word>()) {
                out[item.slug] = ShareCard(word = item.displayName, slug = item.slug, imageURL = item.card.imageUrl, audioURL = item.card.audioUrl)
            }
        }
        return out.values.toList()
    }
}
