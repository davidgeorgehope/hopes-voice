package com.davidgeorgehope.hopesvoice.board

import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.SyncOutcome
import com.davidgeorgehope.hopesvoice.data.SyncClient
import com.davidgeorgehope.hopesvoice.data.SyncPlanner
import com.davidgeorgehope.hopesvoice.data.VoiceAddResult
import com.davidgeorgehope.hopesvoice.data.VoiceAdd
import com.davidgeorgehope.hopesvoice.data.SyncStore
import com.davidgeorgehope.hopesvoice.data.CardApi
import com.davidgeorgehope.hopesvoice.data.AppliedFolderShare
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardEditor
import com.davidgeorgehope.hopesvoice.data.AddedFolder
import com.davidgeorgehope.hopesvoice.data.BoardFinder
import com.davidgeorgehope.hopesvoice.data.FolderLinkChoice
import com.davidgeorgehope.hopesvoice.data.FolderLinks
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
import com.davidgeorgehope.hopesvoice.data.SavedFolder
import com.davidgeorgehope.hopesvoice.data.VoiceSettings
import com.davidgeorgehope.hopesvoice.data.FolderShare
import com.davidgeorgehope.hopesvoice.data.FolderShareException
import com.davidgeorgehope.hopesvoice.data.FolderShareIO
import com.davidgeorgehope.hopesvoice.data.ImportedBoard
import com.davidgeorgehope.hopesvoice.data.ImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.isTypedSlug
import com.davidgeorgehope.hopesvoice.speech.SpeechPart
import com.davidgeorgehope.hopesvoice.data.WordForms
import com.davidgeorgehope.hopesvoice.data.WordClass
import com.davidgeorgehope.hopesvoice.data.VoiceStore
import com.davidgeorgehope.hopesvoice.data.TypingSpeakSettings
import com.davidgeorgehope.hopesvoice.data.TypingSpeak
import com.davidgeorgehope.hopesvoice.data.TYPED_SLUG_PREFIX
import com.davidgeorgehope.hopesvoice.data.MessageVolume
import com.davidgeorgehope.hopesvoice.data.SwitchScanTarget
import com.davidgeorgehope.hopesvoice.data.SwitchScanSettings
import com.davidgeorgehope.hopesvoice.data.SwitchScanGroup
import com.davidgeorgehope.hopesvoice.data.RecentsStore
import com.davidgeorgehope.hopesvoice.data.Recents
import com.davidgeorgehope.hopesvoice.data.MemoryRecentsStore
import com.davidgeorgehope.hopesvoice.data.MemoryVoiceStore
import com.davidgeorgehope.hopesvoice.data.KeyboardPredictor
import com.davidgeorgehope.hopesvoice.data.GridSize
import com.davidgeorgehope.hopesvoice.data.BoardPaging
import com.davidgeorgehope.hopesvoice.data.MemoryBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.MemoryImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.MemoryMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.MemoryProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.MessageBarSettings
import com.davidgeorgehope.hopesvoice.data.MessageChip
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
    /** Multi-edit (#168): choosing buttons in Edit, the chosen ones, and whether Undo has something to undo. */
    val selecting: Boolean = false,
    val selected: Set<String> = emptySet(),
    val canUndoMultiEdit: Boolean = false,
    /** Multi-edit Copy/Paste (#175): whether something copied can be pasted, and the folders Move can use. */
    val canPasteMultiEdit: Boolean = false,
    val moveFolders: List<Pair<String, String>> = emptyList(),
    /** Hidden buttons, shown dimmed while editing. */
    val hiddenIds: Set<String> = emptySet(),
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
    val showForms: Boolean = false,
    val formsCard: WordCard? = null,
    val formsChipId: Long? = null,
    val formsRows: List<WordForms.Row> = emptyList(),
    val showKeyboard: Boolean = false,
    val keyboardText: String = "",
    val keyboardSuggestions: List<String> = emptyList(),
    val wordFormKinds: WordForms.Kinds = WordForms.Kinds.ALL,
    val verbFormLevel: WordForms.VerbLevel = WordForms.VerbLevel.MORE,
    val typingSpeak: TypingSpeakSettings = TypingSpeakSettings.DEFAULT,
    val paging: BoardPaging = BoardPaging.DEFAULT,
    val page: Int = 0,
    val voice: VoiceSettings = VoiceSettings.DEFAULT,
    val quickPhrases: List<String> = com.davidgeorgehope.hopesvoice.data.QuickPhrases.STARTERS.phrases,
    val showPhrases: Boolean = false,
    val folderGridSize: com.davidgeorgehope.hopesvoice.data.FolderGridSize? = null,
    /** Board background and message bar style (#169); defaults match iOS. */
    val boardBackgroundHex: String = com.davidgeorgehope.hopesvoice.data.BoardLook.DEFAULT_BACKGROUND,
    val messageBarStyle: com.davidgeorgehope.hopesvoice.data.MessageBarStyle = com.davidgeorgehope.hopesvoice.data.MessageBarStyle.DEFAULT,
    /** Speak on tap, Tap bar to speak, Clear after speak (#1). */
    val messageBar: MessageBarSettings = MessageBarSettings.DEFAULT,
    val pageCount: Int = 1,
    val pageLabel: String = BoardPaging.label(0, 1),
    val gridColumnsSetting: Int = 0,
    val gridRowsSetting: Int = 0,
    val showMessageVolume: Boolean = false,
    val pendingVolume: MessageVolume = MessageVolume.NORMAL,
    val showRecents: Boolean = true,
    val recentItems: List<BoardItem.Word> = emptyList(),
    val switchScan: SwitchScanSettings = SwitchScanSettings.DEFAULT,
    val scanHighlightId: String? = null,
    val showChecklist: Boolean = false,
    val showHelp: Boolean = false,
    val showScanSetup: Boolean = false,
    val activeHint: String? = null,
    val hintText: String? = null,
    val checklistCompleted: Set<String> = emptySet(),
    val showVoiceConfirm: Boolean = false,
    val voiceConfirmWord: String = "",
    val voiceListening: Boolean = false,
    val voiceError: String? = null,
    val comingSoon: Set<String> = emptySet(),
    /** Starting-board preset and how not-ready words look (#172); null until a caregiver picks one. */
    val starterBoard: com.davidgeorgehope.hopesvoice.data.StarterBoard? = null,
    val notReadyStyle: com.davidgeorgehope.hopesvoice.data.NotReadyStyle = com.davidgeorgehope.hopesvoice.data.NotReadyStyle.COMING_SOON,
    /** "Show a few more words" has a next group to reveal on Home (#172). */
    val canShowMoreWords: Boolean = false,
    val hasSyncToken: Boolean = false,
    val syncStatus: String = "",
    val syncVersion: Int = 0,
    val syncsMessageHistory: Boolean = false,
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
    val hasRecordedVoice: Boolean = false,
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
    private val voices: VoiceStore = MemoryVoiceStore(),
    private val recents: RecentsStore = MemoryRecentsStore(),
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val cardApi: CardApi? = null,
    private val syncStore: SyncStore? = null,
    private val phrases: com.davidgeorgehope.hopesvoice.data.QuickPhrasesStore = com.davidgeorgehope.hopesvoice.data.MemoryQuickPhrasesStore(),
) {
    var state: BoardUiState = BoardUiState()
        private set

    private var nextChipId: Long = 1
    private val folderStack = mutableListOf<FolderCard>()
    private var pendingVolume: MessageVolume = MessageVolume.NORMAL
    private var viewportWide: Boolean = true
    private var boardPage: Int = 0
    private val repeatGuard = RepeatTapGuard()
    val editor: BoardEditor = BoardEditor(overlays)
    private val knownFolders = LinkedHashMap<String, SearchableFolder>()
    private val knownWords = LinkedHashMap<String, SearchableWord>()
    private val actions = mutableMapOf<String, String>()
    private val folderAddsToMessage = mutableSetOf<String>()
    private val folderContents = LinkedHashMap<String, List<BoardItem>>()
    /** Cards and folders seen on any board, so multi-edit (#175) can show a moved or pasted button elsewhere. */
    private val seenWords = LinkedHashMap<String, WordCard>()
    private val seenFolders = LinkedHashMap<String, FolderCard>()
    /** Folders opened by slug, to learn the base members of folders a move takes words out of. */
    private val baseMembers = HashMap<String, List<String>>()
    private val baseParents = HashMap<String, String>()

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
        state = state.copy(
            isEditing = editing,
            hiddenIds = if (editing) overlays.read().hidden else emptySet(),
            selecting = state.selecting && editing,
            selected = if (editing) state.selected else emptySet(),
        )
    }

    private data class MultiEditSnapshot(val hidden: Set<String>, val styles: Map<String, CellStyle>, val overlays: BoardOverlays)
    private val multiEditUndo = ArrayDeque<MultiEditSnapshot>()

    fun setSelecting(on: Boolean) {
        state = state.copy(selecting = on, selected = emptySet())
    }

    fun toggleSelected(slug: String) {
        state = state.copy(selected = if (slug in state.selected) state.selected - slug else state.selected + slug)
    }

    fun selectAll() {
        state = state.copy(selected = state.items.map { it.slug }.toSet())
    }

    private fun rememberForUndo() {
        multiEditUndo.addLast(MultiEditSnapshot(overlays.read().hidden, preferences.read().colors.styles, overlays.read()))
        while (multiEditUndo.size > 20) multiEditUndo.removeFirst()
        state = state.copy(canUndoMultiEdit = true)
    }

    private suspend fun applyMultiEdit(hidden: Set<String>, styles: Map<String, CellStyle>) {
        val current = overlays.read()
        if (current.hidden != hidden) overlays.write(current.copy(hidden = hidden))
        val prefs = preferences.read()
        if (prefs.colors.styles != styles) preferences.write(prefs.copy(colors = prefs.colors.copy(styles = styles)))
        state = state.copy(styles = state.styles.filterKeys { it !in prefs.colors.styles } + styles)
        reloadVisibleBoard()
        state = state.copy(canUndoMultiEdit = multiEditUndo.isNotEmpty())
    }

    suspend fun hideItems(slugs: Collection<String>) {
        if (slugs.isEmpty()) return
        rememberForUndo()
        applyMultiEdit(overlays.read().hidden + slugs, preferences.read().colors.styles)
    }

    suspend fun showItems(slugs: Collection<String>) {
        if (slugs.isEmpty()) return
        rememberForUndo()
        applyMultiEdit(overlays.read().hidden - slugs.toSet(), preferences.read().colors.styles)
    }

    /** New fill for every chosen button; each keeps its own border. */
    suspend fun recolorItems(slugs: Collection<String>, backgroundHex: String) {
        val hex = WordClass.stripHash(backgroundHex) ?: return
        if (slugs.isEmpty()) return
        rememberForUndo()
        val styles = preferences.read().colors.styles.toMutableMap()
        for (slug in slugs) {
            val border = styles[slug]?.borderHex ?: state.styles[slug]?.borderHex ?: CellStyle.DEFAULT.borderHex
            styles[slug] = CellStyle(hex, border)
        }
        applyMultiEdit(overlays.read().hidden, styles)
    }

    // ---- Multi-edit Move, Copy and Paste (#175) ----

    private fun key(folderId: String?) = folderId ?: ""

    private fun effectiveParent(folderSlug: String, overlays: BoardOverlays): String =
        overlays.folderParents[folderSlug] ?: baseParents[folderSlug] ?: ""

    /** Multi-edit ids: folders may arrive as "folder:<slug>" (the shared iOS ids) or as the plain slug. */
    private fun plainId(id: String): String =
        if (id.startsWith("folder:") && isFolderSlug(id.removePrefix("folder:"))) id.removePrefix("folder:") else id

    private fun isFolderSlug(slug: String): Boolean =
        slug in seenFolders || overlays.read().addedFolders.any { it.slug == slug }

    private fun wordCard(slug: String): WordCard? {
        seenWords[slug]?.let { return it }
        overlays.read().addedWords.firstOrNull { it.slug == slug }?.let { return it.asCard() }
        val saved = overlays.read().membershipCards[slug] ?: return null
        if (saved.firstOrNull() != "word") return null
        return WordCard(word = saved.getOrElse(1) { slug }, slug = slug, imageUrl = saved.getOrElse(2) { "" }, audioUrl = saved.getOrElse(3) { "" })
    }

    private fun folderCard(slug: String): FolderCard? {
        seenFolders[slug]?.let { return it }
        overlays.read().addedFolders.firstOrNull { it.slug == slug }?.let { return it.asCard() }
        val saved = overlays.read().membershipCards[slug] ?: return null
        if (saved.firstOrNull() != "folder") return null
        return FolderCard(slug = slug, name = saved.getOrElse(1) { slug }, imageUrl = saved.getOrElse(2) { "" }.ifEmpty { null })
    }

    private fun rememberCards(o: BoardOverlays, slugs: Collection<String>): BoardOverlays {
        val cards = o.membershipCards.toMutableMap()
        for (slug in slugs) {
            if (isFolderSlug(slug)) {
                val f = folderCard(slug) ?: continue
                cards[slug] = listOf("folder", f.name, f.imageUrl.orEmpty())
            } else {
                val w = wordCard(slug) ?: continue
                cards[slug] = listOf("word", w.word, w.imageUrl, w.audioUrl)
            }
        }
        return o.copy(membershipCards = cards)
    }

    /** Folders a Move can send buttons to: every folder seen so far, plus added folders. */
    fun moveDestinations(): List<Pair<String, String>> {
        indexOverlays()
        val o = overlays.read()
        val ids = LinkedHashMap<String, String>()
        for ((slug, f) in seenFolders) if (slug !in o.deleted) ids[slug] = o.labelFor(slug, f.name)
        for (f in o.addedFolders) if (f.targetId == null && f.slug !in o.deleted) ids[f.slug] = o.labelFor(f.slug, f.name)
        return ids.entries.map { it.key to it.value }.sortedBy { it.second.lowercase() }
    }

    private fun descendantsBlocked(folder: String, dest: String?, o: BoardOverlays): Boolean {
        if (dest == null) return false
        if (dest == folder) return true
        var current: String? = dest
        val seen = mutableSetOf(folder)
        while (!current.isNullOrEmpty() && seen.add(current)) {
            if (current == folder) return true
            current = effectiveParent(current, o).ifEmpty { null }
        }
        return current == folder
    }

    private fun addMember(o: BoardOverlays, board: String, slug: String): BoardOverlays {
        val added = o.membershipAdded.toMutableMap()
        val removed = o.membershipRemoved.toMutableMap()
        removed[board] = removed[board].orEmpty() - slug
        if (removed[board].isNullOrEmpty()) removed.remove(board)
        val list = added[board].orEmpty()
        if (slug !in list) added[board] = list + slug
        return o.copy(membershipAdded = added, membershipRemoved = removed)
    }

    private fun removeMember(o: BoardOverlays, board: String, slug: String): BoardOverlays {
        val added = o.membershipAdded.toMutableMap()
        val removed = o.membershipRemoved.toMutableMap()
        added[board] = added[board].orEmpty() - slug
        if (added[board].isNullOrEmpty()) added.remove(board)
        val list = removed[board].orEmpty()
        if (slug !in list) removed[board] = list + slug
        return o.copy(membershipAdded = added, membershipRemoved = removed)
    }

    /** Boards a word is known to be on: base members recorded from fetched folders, plus deltas. */
    private fun boardsContaining(slug: String, o: BoardOverlays): Set<String> {
        val out = mutableSetOf<String>()
        for ((folder, members) in baseMembers) if (slug in members) out.add(folder)
        // Words and folders a caregiver added live on the board they were added to.
        o.addedWords.firstOrNull { it.slug == slug }?.let { out.add(key(it.folderId)) }
        for ((board, list) in o.membershipAdded) if (slug in list) out.add(board)
        for ((board, list) in o.membershipRemoved) if (slug in list) out.remove(board)
        return out
    }

    private suspend fun ensureFolderKnown(folder: String) {
        if (folder in baseMembers) return
        try {
            val board = repository.fetchBoard(folder)
            baseMembers[folder] = board.items.filter { it.kind == BoardItemKind.WORD }.map { it.slug }
            for (item in board.items) {
                if (item.kind == BoardItemKind.WORD) seenWords.putIfAbsent(item.slug, item.asWord())
                else {
                    seenFolders.putIfAbsent(item.slug, item.asFolder())
                    baseParents.putIfAbsent(item.slug, folder)
                }
            }
        } catch (_: Exception) {
        }
    }

    /** Learn which folders hold [slug] by checking every known folder once. */
    private suspend fun learnMemberships() {
        indexOverlays()
        for (slug in seenFolders.keys.toList()) ensureFolderKnown(slug)
        for (f in overlays.read().addedFolders) baseMembers.putIfAbsent(f.slug, emptyList())
    }

    private fun appendOrder(o: BoardOverlays, board: String, slugs: List<String>): BoardOverlays {
        if (slugs.isEmpty()) return o
        val order = o.order.toMutableMap()
        order[board] = order[board].orEmpty() + slugs.filter { it !in order[board].orEmpty() }
        return o.copy(order = order)
    }

    /**
     * Move chosen words into [folderId] (null = Home) and chosen folders under it. A word leaves every
     * board it was on; core-word Home tiles keep their fixed spots. A folder never moves into itself
     * or one of its own folders. Undo restores the boards as they were.
     */
    suspend fun moveItems(slugs: Collection<String>, folderId: String?) {
        if (slugs.isEmpty() || state.usesImportedBoard) return
        learnMemberships()
        val ids = slugs.map { plainId(it) }
        if (folderId != null && folderId in ids) return
        rememberForUndo()
        var o = overlays.read()
        val dest = key(folderId)
        val placed = mutableListOf<String>()
        for (slug in ids) {
            if (isFolderSlug(slug)) {
                if (!descendantsBlocked(slug, folderId, o)) {
                    o = o.copy(folderParents = o.folderParents + (slug to dest))
                }
            } else {
                for (board in boardsContaining(slug, o)) o = removeMember(o, board, slug)
                o = removeMember(o, "", slug)
                if (folderId != null) {
                    o = addMember(o, dest, slug)
                    placed.add(slug)
                } else {
                    o = addMember(o, "", slug)
                    placed.add(slug)
                }
            }
        }
        o = appendOrder(o, dest, placed)
        o = rememberCards(o, ids)
        overlays.write(o)
        state = state.copy(selected = emptySet())
        reloadVisibleBoard()
        state = state.copy(canUndoMultiEdit = multiEditUndo.isNotEmpty())
    }

    fun copyItems(ids: Collection<String>): List<ClipboardItem> {
        if (ids.isEmpty()) return emptyList()
        val slugs = ids.map { plainId(it) }
        val styles = preferences.read().colors.styles
        val o = overlays.read()
        return slugs.mapNotNull { slug ->
            if (isFolderSlug(slug)) {
                val f = folderCard(slug) ?: return@mapNotNull null
                ClipboardItem(slug = slug, isFolder = true, word = f.name, imageUrl = f.imageUrl.orEmpty(), style = styles[slug], label = o.labels[slug])
            } else {
                val w = wordCard(slug) ?: return@mapNotNull null
                ClipboardItem(
                    slug = slug, isFolder = false, word = w.word, imageUrl = w.imageUrl, audioUrl = w.audioUrl,
                    style = styles[slug], label = o.labels[slug], speak = o.speak[slug], followUp = o.followUps[slug],
                )
            }
        }
    }

    /**
     * Paste the copied buttons into the open board, after the buttons already there. Inside a folder a
     * pasted word joins that folder and stays wherever it was; on Home it leaves its folders. Pasted
     * buttons are shown, with the copied colors, labels and spoken text.
     */
    suspend fun pasteClipboard(items: List<ClipboardItem>): Int {
        if (items.isEmpty() || state.usesImportedBoard) return 0
        learnMemberships()
        rememberForUndo()
        var o = overlays.read()
        val destId = state.folderId
        val dest = key(destId)
        val placed = mutableListOf<String>()
        var styles = preferences.read().colors.styles
        var hidden = o.hidden
        val labels = o.labels.toMutableMap()
        val speak = o.speak.toMutableMap()
        val follows = o.followUps.toMutableMap()
        for (item in items) {
            if (item.isFolder) {
                if (!descendantsBlocked(item.slug, destId, o)) o = o.copy(folderParents = o.folderParents + (item.slug to dest))
            } else if (destId != null) {
                o = addMember(o, dest, item.slug)
            } else {
                for (board in boardsContaining(item.slug, o)) o = removeMember(o, board, item.slug)
                o = addMember(o, "", item.slug)
            }
            hidden = hidden - item.slug
            if (item.style != null) styles = styles + (item.slug to item.style)
            if (!item.label.isNullOrEmpty()) labels[item.slug] = item.label
            if (!item.speak.isNullOrEmpty()) speak[item.slug] = item.speak
            if (item.followUp != null && !item.isFolder) follows[item.slug] = item.followUp
            placed.add(item.slug)
        }
        o = o.copy(hidden = hidden, labels = labels, speak = speak, followUps = follows)
        o = appendOrder(o, dest, placed)
        o = rememberCards(o, items.map { it.slug })
        overlays.write(o)
        val prefs = preferences.read()
        if (prefs.colors.styles != styles) preferences.write(prefs.copy(colors = prefs.colors.copy(styles = styles)))
        state = state.copy(selected = emptySet())
        reloadVisibleBoard()
        state = state.copy(canUndoMultiEdit = multiEditUndo.isNotEmpty())
        return items.size
    }

    /** Apply membership deltas (#175) to the buttons a default board shows. */
    private fun applyMembership(items: List<BoardItem>, home: Boolean, boardKey: String): List<BoardItem> {
        val o = overlays.read()
        if (o.membershipAdded.isEmpty() && o.membershipRemoved.isEmpty() && o.folderParents.isEmpty()) return items
        val removed = o.membershipRemoved[boardKey].orEmpty().toSet()
        val coreSlugs = if (home) items.filterIsInstance<BoardItem.Word>().filter { w -> CoreWords.WORDS.any { it.equals(w.card.word, ignoreCase = true) } }.map { it.slug }.toSet() else emptySet()
        val kept = items.filter { item ->
            when (item) {
                is BoardItem.Word -> item.slug !in removed || (home && item.slug in coreSlugs)
                is BoardItem.Folder -> effectiveParent(item.slug, o) == boardKey
            }
        }.toMutableList()
        val present = kept.map { it.slug }.toMutableSet()
        // Folders moved onto this board.
        for ((slug, parent) in o.folderParents) {
            if (parent == boardKey && slug !in present) {
                val card = folderCard(slug) ?: continue
                if (slug in o.deleted) continue
                kept.add(BoardItem.Folder(card))
                present.add(slug)
            }
        }
        for (slug in o.membershipAdded[boardKey].orEmpty()) {
            if (slug in present) continue
            val card = wordCard(slug) ?: continue
            if (slug in o.deleted) continue
            if (slug in o.hidden && !state.isEditing) continue
            kept.add(BoardItem.Word(card))
            present.add(slug)
        }
        val order = o.order[boardKey].orEmpty()
        if (order.isEmpty()) return kept
        val bySlug = kept.associateBy { it.slug }
        val result = ArrayList<BoardItem>()
        val seen = mutableSetOf<String>()
        if (home) {
            for (item in kept) if (item.slug in coreSlugs && seen.add(item.slug)) result.add(item)
        }
        for (slug in order) {
            val item = bySlug[slug] ?: continue
            if (seen.add(slug)) result.add(item)
        }
        for (item in kept) if (seen.add(item.slug)) result.add(item)
        return result
    }

    suspend fun undoMultiEdit(): Boolean {
        val last = multiEditUndo.removeLastOrNull() ?: return false
        val now = overlays.read()
        overlays.write(
            now.copy(
                hidden = last.hidden,
                membershipAdded = last.overlays.membershipAdded,
                membershipRemoved = last.overlays.membershipRemoved,
                folderParents = last.overlays.folderParents,
                membershipCards = last.overlays.membershipCards,
                order = last.overlays.order,
            ),
        )
        applyMultiEdit(last.hidden, last.styles)
        return true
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

    fun beginVoiceConfirm(transcript: String) {
        val word = VoiceAdd.word(from = transcript)
        if (word == null) {
            state = state.copy(
                voiceListening = false,
                voiceError = "I didn't catch a word. Try again.",
                showVoiceConfirm = false,
            )
            return
        }
        state = state.copy(
            showVoiceConfirm = true,
            voiceConfirmWord = word,
            voiceListening = false,
            voiceError = null,
        )
    }

    fun setVoiceConfirmWord(word: String) {
        state = state.copy(voiceConfirmWord = word)
    }

    fun cancelVoiceConfirm() {
        state = state.copy(showVoiceConfirm = false, voiceConfirmWord = "", voiceListening = false, voiceError = null)
    }

    fun setVoiceListening(listening: Boolean) {
        state = state.copy(voiceListening = listening, voiceError = if (listening) null else state.voiceError)
    }

    fun setVoiceError(message: String?) {
        state = state.copy(voiceError = message, voiceListening = false)
    }

    fun confirmVoiceAdd(): VoiceAddResult {
        val result = VoiceAdd.confirm(
            word = state.voiceConfirmWord,
            folderId = state.folderId,
            cards = cardApi,
            localAdd = { word, folder -> editor.addWord(word, folder) },
        )
        when (result) {
            is VoiceAddResult.Empty -> {
                state = state.copy(voiceError = "Type a word to add.")
            }
            is VoiceAddResult.Created -> {
                if (result.posted) editor.addPostedCard(result.card, state.folderId)
                val notice = if (result.localFallback) {
                    "Saved on this device. It will sync when you're back online."
                } else {
                    null
                }
                state = state.copy(
                    showVoiceConfirm = false,
                    voiceConfirmWord = "",
                    voiceListening = false,
                    voiceError = notice,
                )
            }
        }
        return result
    }

    /** Bumped by every load and import; a load whose fetch answers after a newer one started drops its result (#171). */
    private val loadGeneration = java.util.concurrent.atomic.AtomicLong()

    suspend fun loadHome() {
        val generation = loadGeneration.incrementAndGet()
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
            if (generation != loadGeneration.get()) return
            val folders = board.items.filter { it.kind == BoardItemKind.FOLDER }.map { it.asFolder() }
            val words = board.items.filter { it.kind == BoardItemKind.WORD }.map { it.asWord() }
            val existing: (String) -> WordCard? = { label ->
                words.firstOrNull { it.word.equals(label, ignoreCase = true) }
            }
            val coreThenFolders = CoreWords.items(existing = existing, folders = folders)
            val coreSlugs = coreThenFolders.take(CoreWords.WORDS.size).map { it.slug }.toSet()
            homeAllItems = BoardOverlayApplier.applyHome(
                coreThenFolders = coreThenFolders,
                overlays = overlays.read(),
                coreSlugs = coreSlugs,
                includeHidden = true,
            )
            val items = BoardOverlayApplier.applyHome(
                coreThenFolders = coreThenFolders,
                overlays = overlays.read(),
                coreSlugs = coreSlugs,
                includeHidden = state.isEditing,
            )
            val arranged = applyMembership(items, home = true, boardKey = "")
            indexItems(folderId = null, items = arranged)
            folderContents[""] = arranged
            state = state.copy(
                title = "Hope's Voice",
                folderId = null,
                folderName = null,
                items = arranged,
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
            if (generation != loadGeneration.get()) return
            state = state.copy(loading = false, error = error.message ?: "Could not load the board.")
        }
    }

    /**
     * Launch: show Home, then reopen the folders that were open last time (#161). A level whose board no longer
     * exists ends the path there and the shorter path is saved (#152). Stops if a newer load takes over.
     */
    suspend fun restoreLastBoard() {
        val saved = preferences.read().openFolderPath
        loadHome()
        if (saved.isEmpty() || state.error != null) return
        val document = imported.read()
        for (level in saved) {
            val generation = loadGeneration.get()
            val folder = if (document != null) {
                if (document.boards.none { it.id == level.id } || level.id == document.profile.homeBoard) break
                FolderCard(slug = level.id, name = level.name, targetId = level.id)
            } else {
                // Keep every saved stop whose board still exists, as iOS clampedFolderPath and navigation.tla (#195): a
                // stop an after-word jump made need not be a cell on the board before it.
                findFolder(level.id)
                    ?: if (folderBoardExists(level.id)) FolderCard(slug = level.id, name = level.name, targetId = level.id) else break
            }
            if (generation != loadGeneration.get()) return
            folderStack.add(resolvedFolder(folder))
            loadOpenFolder()
            if (state.error != null) {
                folderStack.removeAt(folderStack.lastIndex)
                break
            }
        }
        if (folderStack.size < saved.size) {
            if (folderStack.isEmpty()) loadHome() else loadOpenFolder()
        }
        saveFolderPath()
    }

    private suspend fun folderBoardExists(id: String): Boolean =
        try {
            repository.fetchBoard(id)
            true
        } catch (_: Exception) {
            false
        }

    private fun saveFolderPath() {
        val path = folderStack.map { SavedFolder(it.slug, it.name) }
        val current = preferences.read()
        if (current.openFolderPath != path) preferences.write(current.copy(openFolderPath = path))
    }

    suspend fun openFolder(folder: FolderCard) {
        val openId = folder.targetId ?: folder.slug
        val opening = if (openId == folder.slug) folder else folder.copy(slug = openId, targetId = openId)
        // As iOS CardStore.openFolder(id:) and docs/models/navigation.tla: opening the open board again adds no stop;
        // any other folder is a new stop, even one already further back on the path, so Back retraces the way here.
        if (folderStack.lastOrNull()?.slug != opening.slug) folderStack.add(resolvedFolder(opening))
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

    /** A dimmed "coming soon" button (#172): shown on the board but does nothing when tapped. */
    fun isComingSoon(item: BoardItem): Boolean {
        val soon = state.comingSoon
        if (soon.isEmpty()) return false
        return item.slug in soon || (item is BoardItem.Folder && "folder:${item.slug}" in soon)
    }

    fun tap(item: BoardItem) {
        if (isComingSoon(item)) return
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
            speakChip(card, spoken, custom)
        }
        recordSpoken(listOf(card.slug))
        advanceGuideIfNeeded(highlightId = card.slug)
    }

    fun speakBar() {
        val chips = state.strip.chips
        if (chips.isEmpty()) return
        val parts = speechParts(chips)
        if (parts.any { it !is SpeechPart.Text }) {
            val volume = if (preferences.read().showMessageVolume) pendingVolume.output else 1f
            speaker.speakParts(parts, volume)
            state = state.copy(lastSpoken = state.strip.spokenSentence)
            consumeVolumeIfNeeded()
        } else {
            speakUtterance(state.strip.spokenSentence)
        }
        recordSpoken(state.strip.chips.map { it.card.slug })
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

    // Quick phrases (#164), as on iOS CardStore.

    fun setShowPhrases(show: Boolean) {
        state = state.copy(showPhrases = show, quickPhrases = phrases.read().phrases)
    }

    /** Says a phrase as one sentence and keeps it in the spoken-message history. */
    fun speakPhrase(phrase: String) {
        speakUtterance(phrase)
        val prefs = preferences.read()
        if (prefs.keepMessageHistory) {
            val part = MessageHistoryItem.Part(slug = com.davidgeorgehope.hopesvoice.data.QuickPhrases.SLUG_PREFIX + phrase.lowercase(), text = phrase)
            history.write(listOf(MessageHistoryItem(spokenAtMs = clockMs(), parts = listOf(part))) + history.read())
        }
        publishPrefs()
    }

    /** Puts a phrase on the message bar as one chip; it speaks with the words around it as one sentence. */
    fun addPhraseToMessageBar(phrase: String) {
        val card = WordCard(word = "", slug = com.davidgeorgehope.hopesvoice.data.QuickPhrases.SLUG_PREFIX + phrase.lowercase(), imageUrl = "", audioUrl = "")
        state = state.copy(strip = state.strip.append(card, text = phrase, id = nextChipId++), showPhrases = false)
    }

    fun messageBarText(): String =
        com.davidgeorgehope.hopesvoice.data.QuickPhrases.clean(state.strip.chips.joinToString(" ") { it.spokenText })

    fun saveQuickPhrase(text: String): Boolean {
        val (next, added) = phrases.read().add(text)
        if (!added) return false
        phrases.write(next)
        state = state.copy(quickPhrases = next.phrases)
        return true
    }

    fun deleteQuickPhrase(phrase: String) {
        val next = phrases.read().remove(phrase)
        phrases.write(next)
        state = state.copy(quickPhrases = next.phrases)
    }

    /** Settings: board background from a swatch or typed color; text that is not a color keeps the old one (#169). */
    fun setBoardBackground(raw: String): Boolean {
        val hex = com.davidgeorgehope.hopesvoice.data.BoardLook.normalized(raw) ?: return false
        val prefs = preferences.read()
        preferences.write(prefs.copy(look = prefs.look.copy(backgroundHex = hex)))
        publishPrefs()
        return true
    }

    /** Settings > Message bar switches (#1), saved for this profile. */
    fun setMessageBar(settings: MessageBarSettings) {
        val prefs = preferences.read()
        if (prefs.messageBar == settings) return
        preferences.write(prefs.copy(messageBar = settings))
        publishPrefs()
    }

    fun setMessageBarStyle(style: com.davidgeorgehope.hopesvoice.data.MessageBarStyle) {
        val prefs = preferences.read()
        if (prefs.look.barStyle == style) return
        preferences.write(prefs.copy(look = prefs.look.copy(barStyle = style)))
        publishPrefs()
    }

    /** One button's own color (#167); null goes back to the board's colors. Text that is not a color changes nothing. */
    fun setButtonColor(slug: String, backgroundHex: String?): Boolean {
        val hex = if (backgroundHex == null) null else WordClass.stripHash(backgroundHex) ?: return false
        val prefs = preferences.read()
        val styles = prefs.colors.styles.toMutableMap()
        if (hex == null) styles.remove(slug) else styles[slug] = CellStyle(hex, styles[slug]?.borderHex ?: CellStyle.DEFAULT.borderHex)
        if (styles == prefs.colors.styles) return false
        preferences.write(prefs.copy(colors = prefs.colors.copy(styles = styles)))
        val shown = styles[slug]
        state = state.copy(styles = if (shown != null) state.styles + (slug to shown) else state.styles - slug)
        publishPrefs()
        return true
    }

    /** Saves a framed photo as this button's picture (#167). */
    fun setButtonPicture(slug: String, bytes: ByteArray): Boolean {
        val store = assetStore ?: return false
        if (bytes.isEmpty()) return false
        return store.writeImage(slug, bytes)
    }

    /** Copies another button's saved picture onto this one. */
    fun usePictureFrom(slug: String, fromSlug: String): Boolean {
        val bytes = assetStore?.readImage(fromSlug) ?: return false
        return setButtonPicture(slug, bytes)
    }

    /** Board pictures that match [query], for reuse in the button editor. */
    fun pictureSearch(query: String): List<WordCard> {
        val onBoard = state.items.filterIsInstance<BoardItem.Word>().map { it.card }
        val bySlug = onBoard.associateBy { it.slug }
        val added = overlays.read().addedWords.map { it.asCard() }
        val addedBySlug = added.associateBy { it.slug }
        val cards = onBoard +
            knownWords.values.map { bySlug[it.slug] ?: addedBySlug[it.slug] ?: WordCard(word = it.word, slug = it.slug, imageUrl = "", audioUrl = "") } +
            added
        return com.davidgeorgehope.hopesvoice.data.PictureSearch.matches(cards, query) { card ->
            card.imageUrl.isNotEmpty() || assetStore?.hasImage(card.slug) == true
        }
    }

    /** The board's own buttons that picture a phrase's words. */
    fun pictureCards(phrase: String): List<WordCard> = com.davidgeorgehope.hopesvoice.data.QuickPhrases.pictureCards(phrase) { word ->
        findBoardWord(word)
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
        if (state.isEditing) state = state.copy(hiddenIds = overlays.read().hidden)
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
            hasRecordedVoice = voices.has(item.slug),
        )
    }

    private suspend fun loadOpenFolder() {
        val generation = loadGeneration.incrementAndGet()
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
            if (generation != loadGeneration.get()) return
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
            baseMembers[folder.slug] = fetched.filterIsInstance<BoardItem.Word>().map { it.slug }
            val arranged = applyMembership(items, home = false, boardKey = folder.slug)
            indexItems(folderId = folder.slug, items = arranged)
            folderContents[folder.slug] = arranged
            state = state.copy(
                title = overlays.read().labelFor(folder.slug, folder.name),
                folderId = folder.slug,
                folderName = overlays.read().labelFor(folder.slug, folder.name),
                items = arranged,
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
            if (generation != loadGeneration.get()) return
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

    /** Board grid size for this profile (0 = automatic), as the Settings chips set it. */
    fun setGridSize(columns: Int, rows: Int) {
        preferences.write(preferences.read().copy(gridColumns = columns, gridRows = rows))
        publishPrefs()
    }

    // Per-folder grid size on the default board (#163), as iOS GridLayout: the first change copies the board size.

    private fun boardGridSize(prefs: ProfilePreferences): com.davidgeorgehope.hopesvoice.data.FolderGridSize =
        com.davidgeorgehope.hopesvoice.data.FolderGridSize(
            GridSize.resolveColumns(prefs.gridColumns, viewportWide),
            GridSize.resolveRows(prefs.gridRows, viewportWide),
        )

    private fun updateFolderGrid(change: (com.davidgeorgehope.hopesvoice.data.FolderGridSize?) -> com.davidgeorgehope.hopesvoice.data.FolderGridSize?) {
        val id = state.folderId ?: return
        if (state.usesImportedBoard) return
        val prefs = preferences.read()
        val next = change(prefs.folderGridSizes[id])
        val sizes = if (next == null) prefs.folderGridSizes - id else prefs.folderGridSizes + (id to next)
        preferences.write(prefs.copy(folderGridSizes = sizes))
        publishPrefs()
    }

    fun setFolderGridColumns(count: Int) = updateFolderGrid { size ->
        (size ?: boardGridSize(preferences.read())).copy(columns = count.coerceIn(GridSize.COLUMN_RANGE))
    }

    fun setFolderGridRows(count: Int) = updateFolderGrid { size ->
        (size ?: boardGridSize(preferences.read())).copy(rows = count.coerceIn(GridSize.ROW_RANGE))
    }

    fun clearFolderGridSize() = updateFolderGrid { null }

    /** The open folder's effective size, for the edit-mode steppers. */
    fun folderGridSizeOrBoard(): com.davidgeorgehope.hopesvoice.data.FolderGridSize =
        state.folderGridSize ?: boardGridSize(preferences.read())

    /** Settings: device voice, rate and pitch for this profile (#165). */
    fun setVoice(voice: VoiceSettings) {
        val current = preferences.read()
        preferences.write(current.copy(voice = voice.clamped()))
        publishPrefs()
    }

    fun voiceChoices(): List<com.davidgeorgehope.hopesvoice.data.VoiceOption> = speaker.voices()

    fun tryVoice() {
        speaker.speak(VoiceSettings.SAMPLE, 1f, flush = true)
    }

    private fun publishPrefs() {
        saveFolderPath()
        val prefs = preferences.read()
        speaker.configure(prefs.voice)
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
            wordFormKinds = prefs.wordFormKinds,
            verbFormLevel = prefs.verbFormLevel,
            typingSpeak = prefs.typingSpeak,
            paging = prefs.paging,
            gridColumnsSetting = prefs.gridColumns,
            gridRowsSetting = prefs.gridRows,
            showMessageVolume = prefs.showMessageVolume,
            pendingVolume = pendingVolume,
            page = BoardPaging.clamp(boardPage, pageCountFor(prefs)),
            pageCount = pageCountFor(prefs),
            pageLabel = BoardPaging.label(boardPage, pageCountFor(prefs)),
            showRecents = prefs.showRecents,
            recentItems = recentItems(prefs),
            switchScan = prefs.switchScan,
            comingSoon = overlays.read().let { o -> o.comingSoon - o.hidden },
            starterBoard = prefs.starterBoard,
            notReadyStyle = prefs.resolvedNotReadyStyle,
            canShowMoreWords = canShowMoreWords(prefs),
            syncsMessageHistory = prefs.syncsMessageHistory,
            voice = prefs.voice,
            quickPhrases = phrases.read().phrases,
            folderGridSize = if (state.usesImportedBoard) null else state.folderId?.let { prefs.folderGridSizes[it] },
            boardBackgroundHex = prefs.look.backgroundHex,
            messageBarStyle = prefs.look.barStyle,
            messageBar = prefs.messageBar,
        )
        if (state.slots.isEmpty()) {
            state = state.copy(styles = stylesFor(state.items))
        }
        boardPage = state.page
    }

    private fun speakText(text: String) {
        speakUtterance(text)
    }

    private fun speakChip(card: WordCard, spoken: String, custom: String?) {
        val recording = if (custom == null && voices.has(card.slug)) voices.read(card.slug) else null
        if (recording == null && custom == null) {
            val clip = clipFor(card.slug, card.word)
            if (clip != null) {
                val volume = if (preferences.read().showMessageVolume) pendingVolume.output else 1f
                if (!speaker.playClip(clip, spoken, volume, flush = true)) speaker.speak(spoken, volume, flush = true)
                state = state.copy(lastSpoken = spoken)
                consumeVolumeIfNeeded()
                return
            }
        }
        speakUtterance(spoken, recording = recording)
    }

    /**
     * The button's own voice clip (#172), as iOS SpeechPlayer: the bundled starter or server MP3 for that word. None
     * for a typed word, a lone "I" (the clip says the letter), a button the caregiver renamed or gave other words to
     * say (the clip still says the old word), a button of an imported board (its ids are not server words), or when
     * Settings has buttons speak with the device voice.
     */
    private fun clipFor(slug: String, word: String): ByteArray? {
        val store = assetStore ?: return null
        if (isTypedSlug(slug) || com.davidgeorgehope.hopesvoice.speech.AndroidTtsSpeaker.isLonePronounI(word) || state.usesImportedBoard) return null
        if (preferences.read().voice.buttonsUseDeviceVoice) return null
        val o = overlays.read()
        if (!o.labels[slug].isNullOrBlank() || !o.speak[slug].isNullOrBlank()) return null
        return store.readAudio(slug)
    }

    /** One message's parts in order; neighbouring device-voice words join into one sentence, as iOS speechPlan. */
    private fun speechParts(chips: List<MessageChip>): List<SpeechPart> {
        val parts = mutableListOf<SpeechPart>()
        for (chip in chips) {
            val recording = if (shouldPlayRecording(chip)) voices.read(chip.card.slug) else null
            val clip = if (recording == null && chip.text == null) clipFor(chip.card.slug, chip.card.word) else null
            val part = when {
                recording != null -> SpeechPart.Recording(recording, chip.spokenText)
                clip != null -> SpeechPart.Clip(clip, chip.spokenText)
                else -> SpeechPart.Text(chip.spokenText)
            }
            val last = parts.lastOrNull()
            if (part is SpeechPart.Text && last is SpeechPart.Text) {
                parts[parts.size - 1] = SpeechPart.Text((last.text + " " + part.text).trim())
            } else {
                parts += part
            }
        }
        return parts.filter { it.text.isNotBlank() || it !is SpeechPart.Text }
    }

    private fun shouldPlayRecording(chip: MessageChip): Boolean =
        chip.text == null && !isTypedSlug(chip.card.slug) && voices.has(chip.card.slug)

    private fun speakUtterance(
        text: String,
        recording: ByteArray? = null,
        consume: Boolean = true,
        flush: Boolean = true,
    ) {
        if (text.isBlank() && recording == null) return
        val volume = if (preferences.read().showMessageVolume) pendingVolume.output else 1f
        val played = recording != null && speaker.playRecording(recording, volume, flush)
        if (!played && text.isNotBlank()) {
            speaker.speak(text, volume, flush)
        }
        if (text.isNotBlank()) state = state.copy(lastSpoken = text)
        if (consume) consumeVolumeIfNeeded()
    }

    private fun consumeVolumeIfNeeded() {
        if (!preferences.read().showMessageVolume) return
        pendingVolume = MessageVolume.NORMAL
        state = state.copy(pendingVolume = pendingVolume)
    }

    private fun pageCountFor(prefs: ProfilePreferences = preferences.read()): Int {
        if (!prefs.paging.showButtons) return 1
        val cols = currentColumns(prefs)
        val per = GridSize.resolveRows(prefs.gridRows, wide = viewportWide)
        // Viewing an imported board drops empty top rows for display, so count the rows shown (#213).
        val pageSlots = if (state.usesImportedBoard && !state.isEditing) {
            com.davidgeorgehope.hopesvoice.data.dropEmptyTopRows(state.slots)
        } else {
            state.slots
        }
        val totalRows = if (pageSlots.isNotEmpty()) pageSlots.maxOf { it.row } + 1
        else maxOf(1, (state.items.size + maxOf(cols, 1) - 1) / maxOf(cols, 1))
        return BoardPaging.pageCount(totalRows, per)
    }

    private fun currentColumns(prefs: ProfilePreferences = preferences.read()): Int {
        if (state.usesImportedBoard) return maxOf(1, state.gridCols)
        if (state.isHome) return CoreWords.COLUMNS_PER_ROW
        return GridSize.resolveColumns(prefs.gridColumns, wide = viewportWide)
    }

    private fun currentSource(): BoardSource {
        (repository as? FallbackBoardRepository)?.lastSource?.let { return it }
        return if (repository is FixtureBoardRepository) BoardSource.FIXTURE else BoardSource.API
    }

    fun importedDocument(): BoardImportDocument? = imported.read()

    fun lastPronounOnBar(): String? {
        for (chip in state.strip.chips.asReversed()) {
            if (WordForms.isPronoun(chip.spokenText)) return chip.spokenText
        }
        return null
    }

    fun wordFormLayout(card: WordCard): List<WordForms.Row> {
        val prefs = preferences.read()
        val label = overlays.read().labelFor(card.slug, card.word)
        return WordForms.layout(
            word = label,
            wordClass = WordClass.guess(label),
            kinds = prefs.wordFormKinds,
            verbLevel = prefs.verbFormLevel,
            agreeingPronoun = lastPronounOnBar(),
        )
    }

    fun wordForms(card: WordCard): List<String> = wordFormLayout(card).flatMap { it.forms }

    fun wordFormsForChip(chip: MessageChip): List<String> {
        if (isTypedSlug(chip.card.slug)) return emptyList()
        return wordForms(chip.card)
    }

    fun openForms(card: WordCard): Boolean {
        val rows = wordFormLayout(card)
        val forms = rows.flatMap { it.forms }
        if (forms.size <= 1) return false
        state = state.copy(showForms = true, formsCard = card, formsChipId = null, formsRows = rows, showSearch = false, showKeyboard = false)
        return true
    }

    fun openChipForms(chip: MessageChip): Boolean {
        val forms = wordFormsForChip(chip)
        if (forms.size <= 1) return false
        state = state.copy(
            showForms = true,
            formsCard = chip.card,
            formsChipId = chip.id,
            formsRows = wordFormLayout(chip.card),
            showSearch = false,
            showKeyboard = false,
        )
        return true
    }

    fun closeForms() {
        state = state.copy(showForms = false, formsCard = null, formsChipId = null, formsRows = emptyList())
    }

    fun tapForm(card: WordCard, form: String) {
        val base = overlays.read().labelFor(card.slug, card.word)
        val custom = form.takeIf { it != base }
        val id = nextChipId++
        state = state.copy(strip = state.strip.append(card, text = custom, id = id), showForms = false, formsCard = null, formsRows = emptyList(), formsChipId = null)
        if (messageBar().speakOnTap) speakChip(card, form, custom)
    }

    fun changeChipForm(chipId: Long, form: String) {
        val chip = state.strip.chips.firstOrNull { it.id == chipId } ?: return
        val base = overlays.read().labelFor(chip.card.slug, chip.card.word)
        val custom = form.takeIf { it != base }
        state = state.copy(strip = state.strip.replaceText(chipId, custom), showForms = false, formsCard = null, formsRows = emptyList(), formsChipId = null)
        if (messageBar().speakOnTap) speakChip(chip.card, form, custom)
    }

    fun setShowKeyboard(show: Boolean) {
        state = state.copy(showKeyboard = show, showSearch = false, showForms = false)
        if (show) refreshKeyboardSuggestions()
    }

    fun typeIntoKeyboard(addition: String) {
        val before = state.keyboardText
        if (addition == " " && (before.isEmpty() || before.last() == ' ')) return
        val cue = TypingSpeak.speech(before, addition, preferences.read().typingSpeak)
        state = state.copy(keyboardText = before + addition)
        if (cue != null) speakUtterance(cue, consume = false)
        refreshKeyboardSuggestions()
    }

    fun backspaceKeyboard() {
        val text = state.keyboardText
        if (text.isEmpty()) return
        state = state.copy(keyboardText = text.dropLast(1))
        refreshKeyboardSuggestions()
    }

    fun clearKeyboard() {
        speaker.stop()
        state = state.copy(keyboardText = "", keyboardSuggestions = emptyList())
    }

    fun addTypedToMessageBar(text: String = state.keyboardText) {
        val words = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return
        var strip = state.strip
        for (word in words) {
            val existing = findBoardWord(word)
            val id = nextChipId++
            strip = if (existing != null) {
                strip.append(existing, text = null, id = id)
            } else {
                strip.append(
                    WordCard(word = word, slug = TYPED_SLUG_PREFIX + word.lowercase(), imageUrl = "", audioUrl = ""),
                    text = word,
                    id = id,
                )
            }
        }
        state = state.copy(strip = strip)
    }

    fun speakTyped() {
        val trimmed = state.keyboardText.trim()
        if (trimmed.isEmpty()) {
            speakBar()
            return
        }
        addTypedToMessageBar(trimmed)
        speakUtterance(trimmed)
        state = state.copy(keyboardText = "", keyboardSuggestions = emptyList(), showKeyboard = false)
    }

    fun acceptKeyboardSuggestion(word: String) {
        state = state.copy(keyboardText = KeyboardPredictor.accept(word, state.keyboardText))
        refreshKeyboardSuggestions()
    }

    fun setPendingVolume(level: MessageVolume) {
        pendingVolume = level
        state = state.copy(pendingVolume = level)
    }

    fun setPage(page: Int) {
        boardPage = page
        publishPrefs()
    }

    fun setViewportWide(wide: Boolean) {
        if (viewportWide == wide) return
        viewportWide = wide
        publishPrefs()
    }

    fun previewRecordedVoice(slug: String) {
        val bytes = voices.read(slug) ?: return
        speaker.playRecording(bytes, 1f, true)
    }

    fun speakCue(name: String) {
        if (name.isBlank()) return
        speaker.speak(name, 1f, flush = true)
    }

    fun recentSlugs(): List<String> = Recents.sanitized(recents.read())

    fun clearRecents() {
        recents.write(emptyList())
        publishPrefs()
    }

    fun recordSpoken(slugs: List<String>) {
        recents.write(Recents.record(recents.read(), slugs))
        publishPrefs()
    }

    fun tapRecent(card: WordCard) {
        tapWord(card)
    }

    private fun recentItems(prefs: ProfilePreferences = preferences.read()): List<BoardItem.Word> {
        if (!prefs.showRecents) return emptyList()
        return Recents.sanitized(recents.read()).mapNotNull { slug ->
            wordCardForRecent(slug)?.let { BoardItem.Word(it) }
        }.take(Recents.LIMIT)
    }

    private fun wordCardForRecent(slug: String): WordCard? {
        state.items.filterIsInstance<BoardItem.Word>().firstOrNull { it.slug == slug }?.let { return it.card }
        state.strip.chips.firstOrNull { it.card.slug == slug }?.let { return it.card }
        knownWords[slug]?.let { return wordCardFor(it.slug, it.word) }
        knownWords.values.firstOrNull { it.slug == slug }?.let { return wordCardFor(it.slug, it.word) }
        overlays.read().addedWords.firstOrNull { it.slug == slug }?.let { return it.asCard() }
        return null
    }

    fun scanTargets(): List<SwitchScanTarget> {
        val list = mutableListOf<SwitchScanTarget>()
        if (state.strip.chips.isNotEmpty()) {
            list += SwitchScanTarget("speakSentence", "Speak", SwitchScanGroup.BAR)
            list += SwitchScanTarget("backspaceSentence", "Back", SwitchScanGroup.BAR)
            list += SwitchScanTarget("clearSentence", "Clear", SwitchScanGroup.BAR)
        }
        if (!state.isHome) {
            list += SwitchScanTarget("folderHome", "Home", SwitchScanGroup.FOLDERS)
            if (state.canGoBack) list += SwitchScanTarget("folderBack", "Back", SwitchScanGroup.FOLDERS)
        }
        for (item in recentItems()) {
            list += SwitchScanTarget("recentWord-${item.slug}", item.displayName, SwitchScanGroup.RECENTS)
        }
        val columns = currentColumns()
        val items = if (state.slots.isNotEmpty()) {
            state.slots.mapIndexed { index, slot -> slot.item to (slot.row) }
        } else {
            state.items.mapIndexed { index, item -> item to index / maxOf(columns, 1) }
        }
        for ((item, row) in items) {
            if (item == null) continue
            when (item) {
                is BoardItem.Word -> list += SwitchScanTarget("card-${item.slug}", item.displayName, SwitchScanGroup.BOARD, row = row)
                is BoardItem.Folder -> list += SwitchScanTarget("folder-${item.slug}", item.displayName, SwitchScanGroup.BOARD, row = row)
            }
        }
        return list
    }

    fun activateScanTarget(id: String) {
        when (id) {
            "speakSentence" -> speakBar()
            "backspaceSentence" -> backspace()
            "clearSentence" -> clear()
            "folderHome" -> { /* caller loads home */ }
            "folderBack" -> { /* caller goes back */ }
            else -> {
                when {
                    id.startsWith("recentWord-") -> {
                        val slug = id.removePrefix("recentWord-")
                        recentItems().firstOrNull { it.slug == slug }?.let { tapRecent(it.card) }
                    }
                    id.startsWith("card-") -> {
                        val slug = id.removePrefix("card-")
                        val word = state.items.filterIsInstance<BoardItem.Word>().firstOrNull { it.slug == slug }
                            ?: state.slots.mapNotNull { it.item }.filterIsInstance<BoardItem.Word>().firstOrNull { it.slug == slug }
                        word?.let { tap(it) }
                    }
                    id.startsWith("folder-") -> {
                        val slug = id.removePrefix("folder-")
                        val folder = state.items.filterIsInstance<BoardItem.Folder>().firstOrNull { it.slug == slug }
                            ?: state.slots.mapNotNull { it.item }.filterIsInstance<BoardItem.Folder>().firstOrNull { it.slug == slug }
                        folder?.let { /* caller opens */ }
                    }
                }
            }
        }
    }

    fun setRecordedVoice(slug: String, bytes: ByteArray): Boolean {
        val ok = voices.write(slug, bytes)
        refreshEditorVoice(slug)
        return ok
    }

    fun clearRecordedVoice(slug: String) {
        voices.delete(slug)
        refreshEditorVoice(slug)
    }

    private fun refreshEditorVoice(slug: String) {
        val editor = state.editor
        if (editor != null && editor.slug == slug) {
            state = state.copy(editor = editor.copy(hasRecordedVoice = voices.has(slug)))
        }
    }

    fun hasRecordedVoice(slug: String): Boolean = voices.has(slug)

    fun recordedVoice(slug: String): ByteArray? = voices.read(slug)

    private fun refreshKeyboardSuggestions() {
        val words = (knownWords.values.map { it.word } + state.items.map { it.displayName }).distinct()
        val limit = 5
        state = state.copy(keyboardSuggestions = KeyboardPredictor.suggestions(state.keyboardText, words, limit))
    }

    private fun findBoardWord(word: String): WordCard? {
        val match = { item: BoardItem -> item is BoardItem.Word && item.displayName.equals(word, ignoreCase = true) }
        state.items.firstOrNull(match)?.let { return (it as BoardItem.Word).card }
        knownWords.values.firstOrNull { it.word.equals(word, ignoreCase = true) }?.let {
            return wordCardFor(it.slug, it.word)
        }
        overlays.read().addedWords.firstOrNull { it.word.equals(word, ignoreCase = true) }?.let { return it.asCard() }
        return null
    }

    fun importBoard(document: BoardImportDocument, sidecarDir: File? = null) {
        val report = BoardImport.validate(document)
        if (!report.isValid) {
            state = state.copy(importError = report.errors.joinToString("\n"))
            throw com.davidgeorgehope.hopesvoice.data.BoardImportException(report.errors)
        }
        imported.write(document)
        loadGeneration.incrementAndGet()
        val current = preferences.read()
        preferences.write(
            current.copy(
                colors = ImportedBoard.colorSettings(document.profile),
                display = current.display.copy(
                    wordAbovePicture = ImportedBoard.buttonDisplay(document.profile).wordAbovePicture,
                ),
                messageBar = ImportedBoard.messageBar(document.profile),
                touch = current.touch.copy(afterWord = ImportedBoard.afterWord(document.profile)),
                showRecents = false,
                openFolderPath = emptyList(),
                look = com.davidgeorgehope.hopesvoice.data.BoardLook.fromImport(
                    background = document.profile.background,
                    barStyle = document.profile.messageBar.style,
                    barBackground = document.profile.messageBar.background,
                    extra = document.profile.extra.mapNotNull { (k, v) -> (v as? kotlinx.serialization.json.JsonPrimitive)?.content?.let { k to it } }.toMap(),
                ),
                voice = current.voice.copy(
                    rate = document.profile.voice.rate,
                    pitch = document.profile.voice.pitch,
                    buttonsUseDeviceVoice = document.profile.voice.buttonsUseDeviceVoice ?: current.voice.buttonsUseDeviceVoice,
                ).clamped(),
            ),
        )
        preferences.read().look.let { look -> state = state.copy(boardBackgroundHex = look.backgroundHex, messageBarStyle = look.barStyle) }
        if (sidecarDir != null && assetStore != null) {
            ImportedBoard.copySidecarImages(document, sidecarDir, assetStore)
        }
        indexImported(document)
        state = state.copy(importError = null)
    }

    /** Home's buttons in order, hidden and coming-soon ones included: the seats a starter preset manages (#172). */
    private var homeAllItems: List<BoardItem> = emptyList()

    private fun starterId(item: BoardItem): String = if (item is BoardItem.Folder) "folder:${item.slug}" else item.slug

    private fun starterShownCount(prefs: ProfilePreferences, total: Int): Int =
        prefs.starterShownCount?.coerceIn(0, total)
            ?: com.davidgeorgehope.hopesvoice.data.StarterVocab.shownCount(prefs.resolvedStarterBoard, total)

    private fun canShowMoreWords(prefs: ProfilePreferences = preferences.read()): Boolean {
        if (imported.read() != null || homeAllItems.isEmpty()) return false
        val total = homeAllItems.size
        return com.davidgeorgehope.hopesvoice.data.StarterVocab.nextGroupEnd(starterShownCount(prefs, total), total) != null
    }

    /**
     * Apply a starting-board preset to Home, as iOS applyStarterBoard: the first words stay, the rest become empty
     * spots (hidden) or dimmed "coming soon" seats. Only Home's core words and buttons change; hides inside folders
     * are left alone. Does nothing on an imported board. Reload Home afterwards.
     */
    suspend fun applyStarterBoard(board: com.davidgeorgehope.hopesvoice.data.StarterBoard, style: com.davidgeorgehope.hopesvoice.data.NotReadyStyle) {
        if (imported.read() != null) return
        if (homeAllItems.isEmpty()) loadHome()
        val items = homeAllItems
        if (items.isEmpty()) return
        val count = com.davidgeorgehope.hopesvoice.data.StarterVocab.shownCount(board, items.size)
        preferences.write(preferences.read().copy(starterBoard = board, notReadyStyle = style, starterShownCount = count))
        val notReady = items.drop(count)
        val current = overlays.read()
        val managedSlugs = items.map { it.slug }.toSet()
        val managedIds = items.map { starterId(it) }.toSet()
        overlays.write(
            current.copy(
                hidden = current.hidden - managedSlugs +
                    (if (style == com.davidgeorgehope.hopesvoice.data.NotReadyStyle.HIDDEN) notReady.map { it.slug } else emptyList()),
                comingSoon = current.comingSoon - managedIds +
                    (if (style == com.davidgeorgehope.hopesvoice.data.NotReadyStyle.COMING_SOON) notReady.map { starterId(it) } else emptyList()),
            ),
        )
        loadHome()
        publishPrefs()
    }

    /**
     * Reveal the next group of Home buttons (12 words at a time, then the folders), as iOS showAFewMoreWords. Words
     * already revealed stay. Returns false when everything is shown or the board is imported.
     */
    suspend fun showAFewMoreWords(): Boolean {
        if (imported.read() != null) return false
        if (homeAllItems.isEmpty()) loadHome()
        val items = homeAllItems
        val total = items.size
        val prefs = preferences.read()
        val current = starterShownCount(prefs, total)
        val next = com.davidgeorgehope.hopesvoice.data.StarterVocab.nextGroupEnd(current, total) ?: return false
        val revealed = items.subList(current, next)
        val o = overlays.read()
        overlays.write(
            o.copy(
                hidden = o.hidden - revealed.map { it.slug }.toSet(),
                comingSoon = o.comingSoon - revealed.map { starterId(it) }.toSet(),
            ),
        )
        preferences.write(
            prefs.copy(
                starterShownCount = next,
                starterBoard = com.davidgeorgehope.hopesvoice.data.StarterVocab.board(next, total),
            ),
        )
        loadHome()
        publishPrefs()
        return true
    }

    fun clearImport() {
        imported.delete()
        // As iOS clearImportedBoard: the board look goes back to the default profile's.
        preferences.read().let { preferences.write(it.copy(look = com.davidgeorgehope.hopesvoice.data.BoardLook())) }
        publishPrefs()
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

    /** Folders a new folder button can open (#174): every folder on this board, by name. */
    fun folderLinkChoices(): List<FolderLinkChoice> {
        indexOverlays()
        val overlays = overlays.read()
        return FolderLinks.choices(knownFolders.values, overlays.deleted) { id, fallback -> overlays.labelFor(id, fallback) }
    }

    /**
     * A new folder button on the open board. With [linkId] naming a folder on this board it opens that
     * folder and no folder is made; otherwise it is a new, empty folder named [name], as on iOS.
     */
    fun addFolderButton(name: String, linkId: String? = null): AddedFolder? =
        editor.addFolder(name, state.folderId, targetId = FolderLinks.target(linkId, folderLinkChoices()))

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
                is BoardItem.Word -> {
                    knownWords[item.slug] = SearchableWord(slug = item.slug, word = item.displayName, folderId = folderId)
                    seenWords[item.slug] = item.card
                }
                is BoardItem.Folder -> {
                    seenFolders[item.slug] = item.folder
                    baseParents.putIfAbsent(item.slug, folderId ?: "")
                    knownFolders[item.slug] = SearchableFolder(
                    id = item.folder.targetId ?: item.slug,
                    name = item.displayName,
                    parentId = folderId,
                    canonical = item.folder.targetId.isNullOrBlank() || item.folder.targetId == item.slug,
                    )
                }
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
            knownFolders[folder.slug] = SearchableFolder(
                id = folder.targetId ?: folder.slug,
                name = folder.name,
                parentId = folder.parentId,
                canonical = folder.targetId == null,
            )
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
        overlays.addedFolders.filter { it.targetId == null }.forEach { addChild(it.parentId, it.slug) }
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
