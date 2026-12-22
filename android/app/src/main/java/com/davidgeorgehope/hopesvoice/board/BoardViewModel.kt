package com.davidgeorgehope.hopesvoice.board

import com.davidgeorgehope.hopesvoice.diag.PerfTrace
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverCopy
import kotlinx.coroutines.delay
import kotlinx.coroutines.Job
import com.davidgeorgehope.hopesvoice.data.SwitchScanner
import com.davidgeorgehope.hopesvoice.data.SwitchScanSettings
import com.davidgeorgehope.hopesvoice.data.HelpHint
import com.davidgeorgehope.hopesvoice.data.FileRecentsStore
import com.davidgeorgehope.hopesvoice.data.FileCaregiverHelpStore
import com.davidgeorgehope.hopesvoice.data.ChecklistItem
import com.davidgeorgehope.hopesvoice.data.CaregiverHelp
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode
import com.davidgeorgehope.hopesvoice.caregiver.FilePINStore
import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.caregiver.LegacyCacheMigration
import com.davidgeorgehope.hopesvoice.caregiver.ProfileStore
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.InstallHeadersInterceptor
import com.davidgeorgehope.hopesvoice.data.InstallIdentity
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.ButtonFollowUp
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore
import com.davidgeorgehope.hopesvoice.data.BoardImport
import com.davidgeorgehope.hopesvoice.data.ButtonContentMode
import com.davidgeorgehope.hopesvoice.data.ButtonDisplay
import com.davidgeorgehope.hopesvoice.data.ButtonTextSize
import com.davidgeorgehope.hopesvoice.data.ColorMode
import com.davidgeorgehope.hopesvoice.data.ColorSettings
import com.davidgeorgehope.hopesvoice.data.FileImportedBoardStore
import com.davidgeorgehope.hopesvoice.data.WordForms
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.data.TypingSpeakSettings
import com.davidgeorgehope.hopesvoice.data.MessageVolume
import com.davidgeorgehope.hopesvoice.data.MessageChip
import com.davidgeorgehope.hopesvoice.data.FileVoiceStore
import com.davidgeorgehope.hopesvoice.data.BoardPaging
import com.davidgeorgehope.hopesvoice.data.FolderShareException
import com.davidgeorgehope.hopesvoice.data.FolderShareIO
import com.davidgeorgehope.hopesvoice.data.SearchHit
import com.davidgeorgehope.hopesvoice.data.WordClass
import com.davidgeorgehope.hopesvoice.data.FileMessageHistoryStore
import com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.ImageCache
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.OkHttpGetter

import com.davidgeorgehope.hopesvoice.data.FileSyncStore
import com.davidgeorgehope.hopesvoice.data.FileSyncTokenStore
import com.davidgeorgehope.hopesvoice.data.HttpCardApi
import com.davidgeorgehope.hopesvoice.data.HttpSyncClient
import com.davidgeorgehope.hopesvoice.data.SyncClient
import com.davidgeorgehope.hopesvoice.data.SyncError
import com.davidgeorgehope.hopesvoice.data.SyncPlanner
import com.davidgeorgehope.hopesvoice.data.SyncStatus
import com.davidgeorgehope.hopesvoice.data.SyncStore
import com.davidgeorgehope.hopesvoice.data.SyncWorker
import okhttp3.OkHttpClient
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.speech.Speaker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

data class ProfileRuntime(
    val session: BoardSession,
    val images: ImageCache,
    val syncStore: SyncStore? = null,
)

class BoardViewModel(
    private var session: BoardSession,
    private var imageCache: ImageCache? = null,
    private val caregiver: CaregiverMode,
    private val profiles: ProfileStore,

    private val rebuild: (KidProfile) -> ProfileRuntime,
    private val help: CaregiverHelp = CaregiverHelp(),
    private val tokenStore: FileSyncTokenStore? = null,
    private val baseUrl: String = "",
    private val httpClient: OkHttpClient? = null,
) : ViewModel() {

    /** Buttons copied with multi-edit Copy (#175). Kept when the caregiver switches folders or profiles. */
    private var clipboard: List<com.davidgeorgehope.hopesvoice.board.ClipboardItem> = emptyList()
    private var showScanSetup: Boolean = false
    private val scanner: SwitchScanner = SwitchScanner { seconds, action ->
        val job = viewModelScope.launch {
            delay((seconds * 1000).toLong())
            action()
            publish()
        }
        ({ job.cancel() })
    }

    // decorate() runs while constructing `_state`, so every field it reads must
    // already be initialized. Kotlin initializes properties in declaration order.
    private var showProfiles: Boolean = false
    private var settingPIN: Boolean = false
    private var isEditing: Boolean = false
    /** Buttons whose picture was replaced this run; their image path gets a "#r<n>" suffix so the bitmap cache reloads (#167). */
    private val pictureRevisions = HashMap<String, Int>()
    private var showHistory: Boolean = false
    private var showSettings: Boolean = false
    private var editorItem: BoardItem? = null
    private var syncStore: SyncStore? = null
    private var syncWorker: SyncWorker? = null
    private var syncStatus: SyncStatus = SyncStatus.OFF
    private var syncMessage: String? = null
    private var lastInteractionMs: Long = System.currentTimeMillis()

    private val _state = MutableStateFlow(decorate(session.state))
    val state: StateFlow<BoardUiState> = _state.asStateFlow()

    /** The launch load (restore the last board); launch hooks that change the board wait for it. */
    private var initialLoad: kotlinx.coroutines.Job? = null

    init {
        scanner.onActivate = { target -> activateScan(target.id) }
        scanner.onCue = { name -> session.speakCue(name) }
        // Factory sets syncStore after construction via attachSync; tests leave it unset.
        initialLoad = loadThenWarm { session.restoreLastBoard() }
        viewModelScope.launch {
            while (true) {
                delay(2_000)
                if (caregiver.shouldAutoLock()) lock()
                maybeIdleSync()
            }
        }
    }

    fun attachSync(store: SyncStore?) {
        syncStore = store
        syncWorker = store?.let { SyncWorker(it, deviceName = "Android") }
        syncStatus = if (tokenStore?.read().isNullOrBlank()) SyncStatus.OFF else SyncStatus.IDLE
        applyStagedNow()
        if (hasSyncToken()) {
            viewModelScope.launch { runSync(quiet = true) }
        }
        publish()
    }

    private fun hasSyncToken(): Boolean = !tokenStore?.read().isNullOrBlank()

    private fun noteInteraction() {
        lastInteractionMs = System.currentTimeMillis()
        caregiver.noteInteraction(lastInteractionMs)
    }

    /** Settings: Return to kid mode after this many idle minutes (0 = off) (#166). */
    fun setAutoLockMinutes(minutes: Int) {
        if (!caregiver.isCaregiver) return
        caregiver.autoLockMinutes = minutes
        noteInteraction()
        publish()
    }

    fun autoLockMinutes(): Int = caregiver.autoLockMinutes

    /** Called for every touch on the screen; only moves the caregiver idle clock. */
    fun noteTouch() = caregiver.noteInteraction()

    private fun safeToApply(): Boolean {
        return session.state.strip.isEmpty && !isEditing && !session.state.showVoiceConfirm && !session.state.showEditor
    }

    private fun applyStagedNow() {
        val store = syncStore ?: return
        val plan = SyncPlanner.applyPlan(store) ?: return
        SyncPlanner.writeAndCommit(store, plan.first)
        viewModelScope.launch {
            withContext(Dispatchers.IO) { session.reloadVisibleBoard() }
            publish()
            warmImages()
        }
    }

    private suspend fun maybeIdleSync() {
        if (!hasSyncToken()) return
        if (System.currentTimeMillis() - lastInteractionMs < 20_000L) return
        if (!safeToApply()) return
        if (syncStore?.loadState()?.pending != null) {
            withContext(Dispatchers.Main) { applyStagedNow() }
        }
        runSync(quiet = true)
    }

    private suspend fun runSync(quiet: Boolean) {
        val token = tokenStore?.read() ?: return
        val client = httpClient ?: return
        val worker = syncWorker ?: return
        val store = syncStore ?: return
        if (!quiet) {
            syncStatus = SyncStatus.SYNCING
            withContext(Dispatchers.Main) { publish() }
        }
        try {
            val outcome = withContext(Dispatchers.IO) {
                worker.sync(profiles.active.fileKey, HttpSyncClient(baseUrl, token, client))
            }
            syncStatus = SyncStatus.IDLE
            syncMessage = null
            if (outcome.hasPendingUpdate && (safeToApply() || !quiet)) {
                applyStagedNow()
            }
        } catch (_: SyncError.Offline) {
            syncStatus = SyncStatus.OFFLINE
        } catch (_: SyncError.Unauthorized) {
            syncStatus = SyncStatus.UNAUTHORIZED
        } catch (error: SyncError) {
            syncStatus = SyncStatus.ERROR
            syncMessage = error.message
        } catch (_: Exception) {
            if (!quiet) {
                syncStatus = SyncStatus.ERROR
                syncMessage = "Sync could not finish."
            }
        }
        withContext(Dispatchers.Main) { publish() }
    }

    fun setSyncToken(token: String) {
        if (!caregiver.isCaregiver) return
        tokenStore?.write(token)
        syncStatus = if (hasSyncToken()) SyncStatus.IDLE else SyncStatus.OFF
        syncMessage = null
        publish()
        if (hasSyncToken()) viewModelScope.launch { runSync(quiet = false) }
    }

    fun clearSyncToken() {
        if (!caregiver.isCaregiver) return
        tokenStore?.write(null)
        syncStatus = SyncStatus.OFF
        syncMessage = null
        publish()
    }

    fun syncNow() {
        if (!caregiver.isCaregiver) return
        noteInteraction()
        if (!hasSyncToken()) {
            syncStatus = SyncStatus.OFF
            publish()
            return
        }
        viewModelScope.launch { runSync(quiet = false) }
    }

    fun setSyncsMessageHistory(value: Boolean) {
        if (!caregiver.isCaregiver) return
        session.updatePreferences(session.preferences().copy(syncsMessageHistory = value))
        publish()
    }

    fun startVoiceAdd() {
        if (!caregiver.isCaregiver) return
        noteInteraction()
        session.setVoiceListening(true)
        publish()
    }

    fun onVoiceTranscript(transcript: String) {
        if (!caregiver.isCaregiver) return
        noteInteraction()
        session.beginVoiceConfirm(transcript)
        publish()
    }

    fun onVoiceListenEnded() {
        session.setVoiceListening(false)
        publish()
    }

    fun onVoiceError(message: String) {
        session.setVoiceError(message)
        publish()
    }

    fun setVoiceConfirmWord(word: String) {
        session.setVoiceConfirmWord(word)
        publish()
    }

    fun cancelVoiceConfirm() {
        session.cancelVoiceConfirm()
        publish()
    }

    fun confirmVoiceAdd() {
        if (!caregiver.isCaregiver) return
        noteInteraction()
        viewModelScope.launch {
            withContext(Dispatchers.IO) { session.confirmVoiceAdd() }
            session.reloadVisibleBoard()
            publish()
        }
    }

    fun refreshHome() {
        loadThenWarm { session.loadHome() }
    }

    fun onTap(item: BoardItem) {
        noteInteraction()
        if (isEditing && caregiver.isCaregiver && session.state.selecting) {
            session.toggleSelected(item.slug)
            publish()
            return
        }
        if (isEditing && caregiver.isCaregiver) {
            editorItem = item
            showHistory = false
            showSettings = false
            publish()
            return
        }
        // A dimmed "coming soon" button (#172) neither speaks nor opens.
        if (session.isComingSoon(item)) return
        if (!session.acceptTouch()) return
        PerfTrace.settle(if (item is BoardItem.Folder) "nav-open" else "tap")
        PerfTrace.markTouch(if (item is BoardItem.Folder) "nav-shown" else "tap-shown")
        val action = session.actionFor(item.slug)
        session.tap(item)
        publish()
        when (action) {
            "home" -> goHome()
            "back" -> goBack()
            "clear", "delete-last", "speak-bar" -> return
            else -> when (item) {
                is BoardItem.Word -> loadThenWarm { session.applyAfterWord(item.slug) }
                is BoardItem.Folder -> openFolder(item.folder)
            }
        }
    }

    fun onLongPress(item: BoardItem) {
        if (isEditing && caregiver.isCaregiver) return
        if (session.isComingSoon(item)) return
        if (item is BoardItem.Word) {
            if (session.openForms(item.card)) publish()
        }
    }

    fun onLongPressChip(chip: MessageChip) {
        if (session.openChipForms(chip)) publish()
    }

    fun closeForms() {
        session.closeForms()
        publish()
    }

    fun pickForm(form: String) {
        val chipId = session.state.formsChipId
        val card = session.state.formsCard ?: return
        if (chipId != null) session.changeChipForm(chipId, form) else session.tapForm(card, form)
        publish()
        loadThenWarm { session.applyAfterWord(card.slug) }
    }

    fun goBack() {
        PerfTrace.settle("nav-back")
        loadThenWarm { session.goBack() }
    }

    fun openFolder(folder: FolderCard) {
        loadThenWarm { session.openFolder(folder) }
    }

    fun goHome() {
        PerfTrace.settle("nav-home")
        refreshHome()
    }

    fun speakBar() {
        session.speakBar()
        publish()
    }

    fun tapBar() {
        session.tapBar()
        publish()
    }

    fun backspace() {
        session.backspace()
        publish()
    }

    fun clear() {
        session.clear()
        publish()
    }

    fun requestUnlock() {
        caregiver.unlock()
        offerHelpIfCaregiver()
        publish()
    }

    fun submitPIN(pin: String) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { caregiver.submitPIN(pin) }
            offerHelpIfCaregiver()
            publish()
        }
    }

    fun cancelPIN() {
        caregiver.cancelPIN()
        publish()
    }

    fun lock() {
        session.cancelVoiceConfirm()
        caregiver.lock()
        showProfiles = false
        settingPIN = false
        isEditing = false
        showHistory = false
        showSettings = false
        editorItem = null
        session.setEditing(false)
        help.offerChecklistIfNeeded(isCaregiver = false, isKidMode = true)
        help.offerNextHint(isCaregiver = false, isKidMode = true)
        scanner.stop()
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun startSetPIN() {
        if (!caregiver.isCaregiver) return
        settingPIN = true
        showProfiles = false
        publish()
    }

    fun setPIN(pin: String) {
        if (!caregiver.isCaregiver) return
        viewModelScope.launch {
            val saved = withContext(Dispatchers.IO) { caregiver.setPIN(pin) }
            if (saved) settingPIN = false
            publish()
        }
    }

    fun cancelSetPIN() {
        settingPIN = false
        publish()
    }

    fun clearPIN() {
        if (!caregiver.isCaregiver) return
        viewModelScope.launch {
            withContext(Dispatchers.IO) { caregiver.clearPIN() }
            publish()
        }
    }

    fun openProfiles() {
        if (!caregiver.isCaregiver) return
        showProfiles = true
        publish()
    }

    fun closeProfiles() {
        showProfiles = false
        publish()
    }

    fun switchProfile(id: String) {
        if (!caregiver.isCaregiver) return
        val profile = profiles.profiles.firstOrNull { it.id == id } ?: return
        if (profile.id == profiles.active.id) return
        if (!profiles.switchTo(profile)) return
        bindActiveProfile()
    }

    fun addProfile() {
        if (!caregiver.isCaregiver) return
        profiles.addProfile()
        publish()
    }

    fun duplicateProfile(id: String) {
        if (!caregiver.isCaregiver) return
        val profile = profiles.profiles.firstOrNull { it.id == id } ?: return
        profiles.duplicate(profile)
        publish()
    }

    fun deleteProfile(id: String) {
        if (!caregiver.isCaregiver) return
        val profile = profiles.profiles.firstOrNull { it.id == id } ?: return
        val previous = profiles.active.id
        if (profiles.delete(profile) != null) return
        if (profiles.active.id != previous) {
            bindActiveProfile()
        } else {
            publish()
        }
    }

    fun renameProfile(id: String, name: String) {
        if (!caregiver.isCaregiver) return
        val profile = profiles.profiles.firstOrNull { it.id == id } ?: return
        profiles.setDisplayName(name, profile)
        publish()
    }

    /**
     * Copy to another profile (#175), as iOS copyItems(_:to:named:): the chosen buttons are copied, then
     * on that profile they are shown (unhidden, not coming soon) with this profile's colors, labels and
     * spoken text.
     */
    fun copyItemsToProfile(profileId: String) {
        if (!caregiver.isCaregiver || !isEditing) return
        val chosen = session.state.selected
        val target = profiles.profiles.firstOrNull { it.id == profileId } ?: return
        if (chosen.isEmpty() || target.id == profiles.active.id) return
        clipboard = session.copyItems(chosen)
        val dir = profiles.directoryFor(target)
        val targetOverlays = com.davidgeorgehope.hopesvoice.data.FileBoardOverlayStore(java.io.File(dir, "overlays.json"))
        val targetPrefs = com.davidgeorgehope.hopesvoice.data.FileProfilePreferencesStore(java.io.File(dir, "preferences.json"))
        var o = targetOverlays.read()
        val prefs = targetPrefs.read()
        var styles = prefs.colors.styles
        val labels = o.labels.toMutableMap()
        val speak = o.speak.toMutableMap()
        val follows = o.followUps.toMutableMap()
        var hidden = o.hidden
        var coming = o.comingSoon
        for (item in clipboard) {
            val ids = if (item.isFolder) setOf(item.slug, "folder:" + item.slug) else setOf(item.slug)
            hidden = hidden - ids
            coming = coming - ids
            if (item.style != null) styles = styles + (item.slug to item.style)
            if (!item.label.isNullOrEmpty()) labels[item.slug] = item.label
            if (!item.speak.isNullOrEmpty()) speak[item.slug] = item.speak
            if (item.followUp != null && !item.isFolder) follows[item.slug] = item.followUp
        }
        targetOverlays.write(o.copy(hidden = hidden, comingSoon = coming, labels = labels, speak = speak, followUps = follows))
        if (styles != prefs.colors.styles) targetPrefs.write(prefs.copy(colors = prefs.colors.copy(styles = styles)))
        publish()
    }

    fun multiEdit(action: MultiEditAction) {
        if (!caregiver.isCaregiver || !isEditing) return
        val chosen = session.state.selected
        when (action) {
            MultiEditAction.Start -> session.setSelecting(true)
            MultiEditAction.Done -> session.setSelecting(false)
            MultiEditAction.SelectAll -> session.selectAll()
            MultiEditAction.Hide -> loadThenWarm { session.hideItems(chosen) }
            MultiEditAction.Show -> loadThenWarm { session.showItems(chosen) }
            is MultiEditAction.Color -> loadThenWarm { session.recolorItems(chosen, action.hex) }
            MultiEditAction.Undo -> loadThenWarm { session.undoMultiEdit() }
            is MultiEditAction.Move -> loadThenWarm { session.moveItems(chosen, action.folderId) }
            MultiEditAction.Copy -> if (chosen.isNotEmpty()) clipboard = session.copyItems(chosen)
            MultiEditAction.Paste -> loadThenWarm { session.pasteClipboard(clipboard) }
        }
        publish()
    }

    fun toggleEditing() {
        if (!caregiver.isCaregiver) return
        isEditing = !isEditing
        session.setEditing(isEditing)
        editorItem = null
        showHistory = false
        showSettings = false
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun openHistory() {
        showHistory = true
        showSettings = false
        showProfiles = false
        publish()
    }

    fun closeHistory() {
        showHistory = false
        publish()
    }

    fun replayHistory(item: MessageHistoryItem) {
        session.replayHistory(item, speak = true)
        showHistory = false
        publish()
    }

    fun clearHistory() {
        if (!caregiver.isCaregiver) return
        session.clearHistory()
        publish()
    }

    fun openSettings() {
        if (!caregiver.isCaregiver) return
        showSettings = true
        showHistory = false
        showProfiles = false
        publish()
    }

    fun closeSettings() {
        showSettings = false
        publish()
    }

    fun updatePreferences(next: ProfilePreferences) {
        if (!caregiver.isCaregiver) return
        session.updatePreferences(next)
        publish()
    }

    fun setHoldToSelect(seconds: Double) {
        val prefs = session.preferences()
        val value = seconds.takeIf { it > 0 }
        updatePreferences(prefs.copy(touch = prefs.touch.copy(holdToSelectSeconds = value)))
    }

    fun setIgnoreRepeat(seconds: Double) {
        val prefs = session.preferences()
        val value = seconds.takeIf { it > 0 }
        updatePreferences(prefs.copy(touch = prefs.touch.copy(ignoreRepeatSeconds = value)))
    }

    fun setAfterWordDefault(value: AfterWord) {
        val prefs = session.preferences()
        updatePreferences(prefs.copy(touch = prefs.touch.copy(afterWord = value)))
    }

    fun setKeepHistory(keep: Boolean) {
        updatePreferences(session.preferences().copy(keepMessageHistory = keep))
    }

    fun setColorMode(mode: ColorMode) {
        val prefs = session.preferences()
        val scheme = if (mode == ColorMode.CUSTOM) "custom" else WordClass.FITZGERALD_SCHEME
        val applied = if (mode == ColorMode.CUSTOM) ColorMode.BORDER else mode
        updatePreferences(prefs.copy(colors = prefs.colors.copy(scheme = scheme, mode = applied)))
        loadThenWarm { session.reloadVisibleBoard() }
    }

    // Per-folder grid size (#163), caregiver edit mode only.
    fun folderGridSize(): com.davidgeorgehope.hopesvoice.data.FolderGridSize? =
        if (caregiver.isCaregiver && isEditing) session.folderGridSizeOrBoard() else null
    fun setFolderGridColumns(count: Int) { if (caregiver.isCaregiver) { session.setFolderGridColumns(count); publish() } }
    fun setFolderGridRows(count: Int) { if (caregiver.isCaregiver) { session.setFolderGridRows(count); publish() } }
    fun clearFolderGridSize() { if (caregiver.isCaregiver) { session.clearFolderGridSize(); publish() } }

    // Quick phrases (#164): open to the child as on iOS (its default), editing for caregivers.
    fun openPhrases() { noteInteraction(); session.setShowPhrases(true); publish() }
    fun closePhrases() { session.setShowPhrases(false); publish() }
    fun speakPhrase(phrase: String) { noteInteraction(); session.speakPhrase(phrase); publish() }
    fun addPhraseToMessageBar(phrase: String) { session.addPhraseToMessageBar(phrase); publish() }
    fun saveQuickPhrase(text: String): Boolean = session.saveQuickPhrase(text).also { publish() }
    fun deleteQuickPhrase(phrase: String) { if (!caregiver.isCaregiver) return; session.deleteQuickPhrase(phrase); publish() }
    fun messageBarText(): String = session.messageBarText()
    fun phrasePictures(phrase: String): List<com.davidgeorgehope.hopesvoice.data.WordCard> = session.pictureCards(phrase)

    /** Settings: device voice, rate and pitch (#165). */
    fun setVoice(voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings) {
        if (!caregiver.isCaregiver) return
        session.setVoice(voice)
        publish()
    }

    fun tryVoice() = session.tryVoice()

    fun voiceChoices(): List<com.davidgeorgehope.hopesvoice.data.VoiceOption> = session.voiceChoices()

    /** Settings: a caregiver's color for one word type (#1). */
    fun setWordTypeColor(wordClass: WordClass, hex: String) {
        val prefs = session.preferences()
        val colors = com.davidgeorgehope.hopesvoice.data.WordTypeColors.setting(hex, wordClass, prefs.colors.colors)
        if (colors == prefs.colors.colors) return
        updatePreferences(prefs.copy(colors = prefs.colors.copy(colors = colors)))
        loadThenWarm { session.reloadVisibleBoard() }
    }

    /** Settings: board background (#169); false when the text is not a color. */
    fun setBoardBackground(raw: String): Boolean {
        val ok = session.setBoardBackground(raw)
        publish()
        return ok
    }

    fun setMessageBarStyle(style: com.davidgeorgehope.hopesvoice.data.MessageBarStyle) {
        session.setMessageBarStyle(style)
        publish()
    }

    /** Settings: Speak on tap, Tap bar to speak, Clear after speak (#1). */
    fun setMessageBar(settings: com.davidgeorgehope.hopesvoice.data.MessageBarSettings) {
        if (!caregiver.isCaregiver) return
        session.setMessageBar(settings)
        publish()
    }

    /** Settings: Use standard colors (#1). */
    fun useStandardWordTypeColors() {
        val prefs = session.preferences()
        updatePreferences(prefs.copy(colors = prefs.colors.copy(colors = com.davidgeorgehope.hopesvoice.data.WordTypeColors.standard(prefs.colors.colors))))
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun setContentMode(mode: ButtonContentMode) {
        val prefs = session.preferences()
        updatePreferences(prefs.copy(display = prefs.display.copy(content = mode)))
    }

    fun setWordAbovePicture(value: Boolean) {
        val prefs = session.preferences()
        updatePreferences(prefs.copy(display = prefs.display.copy(wordAbovePicture = value)))
    }

    fun setTextSize(size: ButtonTextSize) {
        val prefs = session.preferences()
        updatePreferences(prefs.copy(display = prefs.display.copy(textSize = size)))
    }

    fun setChildCanSearch(value: Boolean) {
        updatePreferences(session.preferences().copy(childCanSearch = value))
    }

    fun setWordFormKinds(kinds: WordForms.Kinds) {
        updatePreferences(session.preferences().copy(wordFormKinds = kinds))
    }

    fun setVerbFormLevel(level: WordForms.VerbLevel) {
        updatePreferences(session.preferences().copy(verbFormLevel = level))
    }

    fun setTypingSpeak(value: TypingSpeakSettings) {
        updatePreferences(session.preferences().copy(typingSpeak = value))
    }

    fun setPaging(value: BoardPaging) {
        updatePreferences(session.preferences().copy(paging = value))
        publish()
    }

    fun setGridColumns(value: Int) {
        updatePreferences(session.preferences().copy(gridColumns = value))
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun setGridRows(value: Int) {
        updatePreferences(session.preferences().copy(gridRows = value))
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun setShowMessageVolume(value: Boolean) {
        updatePreferences(session.preferences().copy(showMessageVolume = value))
    }

    /** Settings › Start with (#172): a caregiver picks how full Home starts and how not-ready words look. */
    fun setStarterBoard(board: com.davidgeorgehope.hopesvoice.data.StarterBoard, style: com.davidgeorgehope.hopesvoice.data.NotReadyStyle) {
        if (!caregiver.isCaregiver) return
        loadThenWarm { session.applyStarterBoard(board, style) }
    }

    /** "Show a few more words" (#172): the next group of Home buttons comes onto the board. */
    fun showAFewMoreWords() {
        if (!caregiver.isCaregiver) return
        loadThenWarm { session.showAFewMoreWords() }
    }

    /** Launch hook only (debug and perf builds): -StarterBoard / -NotReady, as the iOS launch arguments. */
    internal fun applyStarterFromLaunch(board: com.davidgeorgehope.hopesvoice.data.StarterBoard, style: com.davidgeorgehope.hopesvoice.data.NotReadyStyle) {
        // After the launch load, as iOS waits for the board, so the two never write the board state at once.
        viewModelScope.launch {
            initialLoad?.join()
            loadThenWarm { session.applyStarterBoard(board, style) }
        }
    }

    fun setShowRecents(value: Boolean) {
        updatePreferences(session.preferences().copy(showRecents = value))
    }

    fun clearRecents() {
        session.clearRecents()
        publish()
    }

    fun tapRecent(item: BoardItem) {
        if (item is BoardItem.Word) {
            session.tapRecent(item.card)
            publish()
        }
    }

    fun setSwitchScan(value: SwitchScanSettings) {
        updatePreferences(session.preferences().copy(switchScan = value))
        scanner.apply(value)
        publish()
    }

    fun openScanSetup() {
        if (!caregiver.isCaregiver) return
        showScanSetup = true
        publish()
    }

    fun closeScanSetup() {
        showScanSetup = false
        publish()
    }

    fun saveScanSetup(value: SwitchScanSettings) {
        showScanSetup = false
        setSwitchScan(value)
    }

    fun handleScanKey(key: String): Boolean {
        val used = scanner.handleKey(key)
        if (used) publish()
        return used
    }

    fun toggleChecklistItem(item: ChecklistItem) {
        if (!caregiver.isCaregiver) return
        help.toggle(item)
        publish()
    }

    fun skipChecklist() {
        help.skipForNow()
        publish()
    }

    fun dismissChecklistForGood() {
        help.dismissForGood()
        publish()
    }

    fun openHelp() {
        if (!caregiver.isCaregiver) return
        help.presentHelp()
        publish()
    }

    fun closeHelp() {
        help.closeHelp()
        publish()
    }

    fun dismissHint() {
        help.dismissHint()
        help.offerNextHint(isCaregiver = caregiver.isCaregiver, isKidMode = !caregiver.isCaregiver)
        publish()
    }

    fun suppressHint() {
        val hint = help.activeHint ?: return
        help.suppressHint(hint)
        help.offerNextHint(isCaregiver = caregiver.isCaregiver, isKidMode = !caregiver.isCaregiver)
        publish()
    }

    fun activateScan(id: String) {
        when (id) {
            "folderHome" -> loadThenWarm { session.loadHome() }
            "folderBack" -> loadThenWarm { session.goBack() }
            else -> {
                if (id.startsWith("folder-") && !id.startsWith("folderHome") && !id.startsWith("folderBack")) {
                    val slug = id.removePrefix("folder-")
                    val folder = session.state.items.filterIsInstance<com.davidgeorgehope.hopesvoice.data.BoardItem.Folder>()
                        .firstOrNull { it.slug == slug }
                        ?: session.state.slots.mapNotNull { it.item }.filterIsInstance<com.davidgeorgehope.hopesvoice.data.BoardItem.Folder>()
                            .firstOrNull { it.slug == slug }
                    if (folder != null) {
                        loadThenWarm { session.openFolder(folder.folder) }
                        return
                    }
                }
                session.activateScanTarget(id)
                publish()
            }
        }
        scanner.moveToStart()
        publish()
    }

    fun setPendingVolume(level: MessageVolume) {
        session.setPendingVolume(level)
        publish()
    }

    fun setPage(page: Int) {
        session.setPage(page)
        publish()
    }

    fun setViewportWide(wide: Boolean) {
        session.setViewportWide(wide)
        publish()
    }

    fun previewRecordedVoice(slug: String) {
        session.previewRecordedVoice(slug)
    }

    fun openKeyboard() {
        session.setShowKeyboard(true)
        publish()
    }

    fun closeKeyboard() {
        session.setShowKeyboard(false)
        publish()
    }

    fun typeIntoKeyboard(addition: String) {
        session.typeIntoKeyboard(addition)
        publish()
    }

    fun backspaceKeyboard() {
        session.backspaceKeyboard()
        publish()
    }

    fun clearKeyboard() {
        session.clearKeyboard()
        publish()
    }

    fun addTypedToBar() {
        session.addTypedToMessageBar()
        session.clearKeyboard()
        session.setShowKeyboard(false)
        publish()
    }

    fun speakTyped() {
        session.speakTyped()
        publish()
    }

    fun acceptKeyboardSuggestion(word: String) {
        session.acceptKeyboardSuggestion(word)
        publish()
    }

    fun saveRecordedVoice(slug: String, bytes: ByteArray) {
        if (!caregiver.isCaregiver) return
        session.setRecordedVoice(slug, bytes)
        publish()
    }

    /** Button editor: this button's own color, or null for the board's colors (#167). */
    fun setButtonColor(slug: String, hex: String?) {
        if (!caregiver.isCaregiver) return
        if (!session.setButtonColor(slug, hex)) return
        loadThenWarm { session.reloadVisibleBoard() }
    }

    /** Saves a framed photo as the button's picture (#167). */
    fun saveButtonPicture(slug: String, bytes: ByteArray) {
        if (!caregiver.isCaregiver) return
        viewModelScope.launch {
            val saved = withContext(Dispatchers.IO) { session.setButtonPicture(slug, bytes) }
            if (saved) pictureRevisions[slug] = (pictureRevisions[slug] ?: 0) + 1
            publish()
        }
    }

    /** Copies another board picture onto the button, fetching it first if it is not saved yet. */
    fun useButtonPictureFrom(slug: String, from: com.davidgeorgehope.hopesvoice.data.WordCard) {
        if (!caregiver.isCaregiver) return
        viewModelScope.launch {
            val saved = withContext(Dispatchers.IO) {
                if (from.imageUrl.isNotEmpty()) imageCache?.fetch(from.slug, from.imageUrl)
                session.usePictureFrom(slug, from.slug)
            }
            if (saved) pictureRevisions[slug] = (pictureRevisions[slug] ?: 0) + 1
            publish()
        }
    }

    fun pictureSearch(query: String): List<Pair<com.davidgeorgehope.hopesvoice.data.WordCard, String?>> =
        session.pictureSearch(query).map { it to imageCache?.cachedPath(it.slug) }

    fun clearRecordedVoice(slug: String) {
        if (!caregiver.isCaregiver) return
        session.clearRecordedVoice(slug)
        publish()
    }

    fun openSearch() {
        if (!caregiver.isCaregiver && !session.preferences().childCanSearch) return
        showSettings = false
        showHistory = false
        session.setShowSearch(true)
        publish()
    }

    fun closeSearch() {
        session.setShowSearch(false)
        publish()
    }

    fun search(query: String) {
        if (!caregiver.isCaregiver && !session.preferences().childCanSearch) return
        session.search(query)
        publish()
    }

    fun pickSearchHit(hit: SearchHit) {
        session.startGuide(hit)
        showSettings = false
        publish()
    }

    fun cancelGuide() {
        session.cancelGuide()
        publish()
    }

    /** [deleteSidecarAfter]: the folder is a temporary copy (Import board folder); remove it once its pictures are in. */
    fun importBoardJson(text: String, sidecarDir: File? = null, deleteSidecarAfter: Boolean = false) {
        if (!caregiver.isCaregiver) return
        importBoard(text, sidecarDir, deleteSidecarAfter)
    }

    /** Launch-time import for UI tests and the speed gate (debug and perf builds only; see diag/LaunchHooks). */
    internal fun importBoardFromLaunch(text: String, sidecarDir: File?) = importBoard(text, sidecarDir)

    /** Launch-time "start from the default board" for UI tests (debug and perf builds only). */
    internal fun clearImportFromLaunch() {
        session.clearImport()
        loadThenWarm { session.loadHome() }
    }

    private fun importBoard(text: String, sidecarDir: File?, deleteSidecarAfter: Boolean = false) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                try {
                    session.importBoard(BoardImport.decodeAndValidate(text), sidecarDir)
                    session.loadHome()
                } catch (_: Exception) {
                    // session.importError already holds the reason
                } finally {
                    if (deleteSidecarAfter) sidecarDir?.deleteRecursively()
                }
            }
            showSettings = false
            publish()
            warmImages()
        }
    }

    fun exportBoardJson(): String = BoardImport.encode(session.exportBoard())

    fun exportBoardFileName(): String = "HopesVoice-board.json"

    fun removeImportedBoard() {
        if (!caregiver.isCaregiver) return
        session.clearImport()
        loadThenWarm { session.loadHome() }
        showSettings = false
    }

    fun importFolderJson(text: String) {
        if (!caregiver.isCaregiver) return
        loadThenWarm {
            session.importFolderShare(FolderShareIO.decode(text))
            session.reloadVisibleBoard()
        }
        showSettings = false
    }

    fun exportFolderJson(): Pair<String, String>? {
        val folderId = session.state.folderId ?: return null
        return try {
            val share = session.exportFolderShare(folderId)
            FolderShareIO.fileName(share.folderName) to FolderShareIO.encode(share)
        } catch (_: FolderShareException) {
            null
        }
    }

    fun closeEditor() {
        editorItem = null
        publish()
    }

    fun saveEditor(label: String, spoken: String, afterEncoded: String?) {
        if (!caregiver.isCaregiver) return
        val slug = editorItem?.slug ?: return
        session.editor.rename(slug, label)
        if (editorItem is BoardItem.Word) {
            session.editor.setSpokenText(slug, spoken)
        }
        val after = if (afterEncoded.isNullOrBlank()) null else AfterWord.decode(afterEncoded)
        session.editor.setFollowUp(slug, ButtonFollowUp(after = after, onHold = session.overlays().followUp(slug).onHold))
        editorItem = null
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun hideEditorItem() {
        if (!caregiver.isCaregiver) return
        val slug = editorItem?.slug ?: return
        session.editor.hide(slug)
        editorItem = null
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun deleteEditorItem() {
        if (!caregiver.isCaregiver) return
        val slug = editorItem?.slug ?: return
        session.editor.delete(slug)
        editorItem = null
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun moveEditorItem(steps: Int) {
        if (!caregiver.isCaregiver) return
        val item = editorItem ?: return
        session.editor.move(item.slug, session.state.folderId, steps, session.state.items.map { it.slug })
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun addWord(label: String) {
        if (!caregiver.isCaregiver) return
        session.editor.addWord(label, session.state.folderId)
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    /** [linkId]: an existing folder the new button opens (#174); null makes a new folder. */
    fun addFolder(name: String, linkId: String? = null) {
        if (!caregiver.isCaregiver) return
        session.addFolderButton(name, linkId)
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun folderLinkChoices(): List<com.davidgeorgehope.hopesvoice.data.FolderLinkChoice> =
        if (caregiver.isCaregiver) session.folderLinkChoices() else emptyList()

    fun openEditorFolder() {
        val folder = (editorItem as? BoardItem.Folder)?.folder ?: return
        editorItem = null
        isEditing = false
        session.setEditing(false)
        openFolder(folder)
    }

    private fun bindActiveProfile() {
        val runtime = rebuild(profiles.active)
        session = runtime.session
        imageCache = runtime.images
        attachSync(runtime.syncStore)
        loadThenWarm { session.restoreLastBoard() }
    }

    private fun publish() {
        refreshScanner()
        _state.value = decorate(session.state)
    }

    private fun offerHelpIfCaregiver() {
        if (!caregiver.isCaregiver) return
        help.offerChecklistIfNeeded(isCaregiver = true, isKidMode = false)
        help.offerNextHint(isCaregiver = true, isKidMode = false)
    }

    private fun refreshScanner() {
        val settings = session.preferences().switchScan
        if (scanner.settings != settings) scanner.apply(settings)
        if (settings.mode != com.davidgeorgehope.hopesvoice.data.SwitchScanMode.OFF) {
            val targets = session.scanTargets()
            if (targets != scanner.targets) scanner.setTargets(targets)
        } else if (scanner.currentID != null) {
            scanner.stop()
        }
    }

    private fun decorate(board: BoardUiState): BoardUiState =
        board.copy(
            canPasteMultiEdit = clipboard.isNotEmpty() && !board.usesImportedBoard,
            moveFolders = if (board.selecting && !board.usesImportedBoard) session.moveDestinations() else emptyList(),
            imagePaths = currentImagePaths(),
            isCaregiver = caregiver.isCaregiver,
            awaitingPIN = caregiver.awaitingPIN,
            settingPIN = settingPIN,
            pinMessage = if (settingPIN) null else CaregiverCopy.pinMessage(caregiver),
            hasPIN = caregiver.hasPIN,
            profiles = profiles.profiles.map { profile ->
                ProfileRow(
                    id = profile.id,
                    name = profiles.displayName(profile),
                    active = profile.id == profiles.active.id,
                )
            },
            activeProfileId = profiles.active.id,
            activeProfileName = profiles.activeName,
            showProfiles = showProfiles && caregiver.isCaregiver,
            isEditing = isEditing && caregiver.isCaregiver,
            showHistory = showHistory,
            showSettings = showSettings && caregiver.isCaregiver,
            showEditor = editorItem != null && caregiver.isCaregiver,
            editor = editorItem?.let { session.draftFor(it) },
            scanHighlightId = scanner.highlightID,
            showChecklist = help.showingChecklist && caregiver.isCaregiver,
            showHelp = help.showingHelp && caregiver.isCaregiver,
            showScanSetup = showScanSetup && caregiver.isCaregiver,
            activeHint = if (caregiver.isCaregiver) help.activeHint?.encode() else null,
            hintText = if (caregiver.isCaregiver) help.activeHint?.text else null,
            checklistCompleted = help.completedItems.map { it.encode() }.toSet(),
            hasSyncToken = hasSyncToken(),
            syncStatus = syncStatus.text(version = syncStore?.loadState()?.baseVersion ?: 0, message = syncMessage),
            syncVersion = syncStore?.loadState()?.baseVersion ?: 0,
            syncsMessageHistory = board.syncsMessageHistory,
        )

    private fun currentImagePaths(): Map<String, String> {
        val cache = imageCache ?: return emptyMap()
        val slugs = session.state.items.map { it.slug } +
            session.state.strip.chips.map { it.card.slug } +
            session.state.recentItems.map { it.slug }
        val paths = cache.pathsFor(slugs)
        if (pictureRevisions.isEmpty()) return paths
        return paths.mapValues { (slug, path) -> pictureRevisions[slug]?.let { "$path#r$it" } ?: path }
    }

    private fun loadThenWarm(block: suspend () -> Unit): kotlinx.coroutines.Job {
        val held = PerfTrace.hold()
        return viewModelScope.launch {
            try {
                withContext(Dispatchers.IO) { block() }
                publish()
            } finally {
                PerfTrace.release(held)
            }
            warmImages()
        }
    }

    private fun warmImages() {
        val cache = imageCache ?: return
        val items = session.state.items.toList()
        viewModelScope.launch(Dispatchers.IO) {
            items.forEach { item ->
                val url = item.imageUrl
                if (!url.isNullOrBlank()) {
                    cache.fetch(item.slug, url)
                }
                if (item is BoardItem.Word && item.card.audioUrl.isNotBlank()) {
                    cache.fetchAudio(item.slug, item.card.audioUrl)
                }
            }
            publish()
        }
    }

    class Factory(
        private val baseUrl: String,
        private val speaker: Speaker,
        private val filesDir: File,
        /** Opens a file of the bundled starter pack (assets/starter); null in tests. */
        private val openStarterFile: (String) -> java.io.InputStream? = { null },
    ) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T {
            val root = File(filesDir, "hopesvoice")
            val legacyCache = File(filesDir, "hopesvoice-cache")
            // First, before anything writes into root: an empty root means a brand-new install.
            val identity = InstallIdentity.resolve(root = root, legacyCache = legacyCache)
            val profiles = ProfileStore(root)
            LegacyCacheMigration.migrate(
                legacyCache = legacyCache,
                profiles = profiles,
            )
            val caregiver = CaregiverMode(
                pinStore = FilePINStore(File(root, "caregiver-pin")),
                attemptsFile = File(root, "caregiver-pin-attempts"),
                autoLockFile = File(root, "caregiver-autolock"),
            )
            val client = ApiBoardRepository.defaultClient().newBuilder()
                .addInterceptor(InstallHeadersInterceptor(identity, baseUrl))
                .build()
            val tokenStore = FileSyncTokenStore(File(root, "sync-token"))
            val cards = HttpCardApi(baseUrl = baseUrl, client = client)
            fun stack(profile: KidProfile): ProfileRuntime {
                val dir = profiles.directoryFor(profile)
                val store = AssetStore(dir)
                val repository = FallbackBoardRepository(
                    api = ApiBoardRepository(baseUrl = baseUrl, client = client),
                    fixture = BundledFixtures.repository(),
                    store = store,
                )
                val images = ImageCache(
                    store = store,
                    http = OkHttpGetter(client),
                    baseUrl = baseUrl,
                )
                val prefs = FileProfilePreferencesStore(File(dir, "preferences.json"))
                val overlays = FileBoardOverlayStore(File(dir, "overlays.json"))
                val history = FileMessageHistoryStore(File(dir, "history.json"))
                val imported = FileImportedBoardStore(File(dir, "import.json"))
                val voices = FileVoiceStore(File(dir, "assets"))
                // A brand-new install opens on the bundled starter words and pictures, offline too (#162).
                if (profile.id == profiles.active.id) {
                    com.davidgeorgehope.hopesvoice.data.StarterPack.seedIfNew(identity, store, imported, openStarterFile)
                }
                // Starter words play their bundled voice clips, on installs seeded before the clips shipped too (#172).
                com.davidgeorgehope.hopesvoice.data.StarterPack.installVoices(store, openStarterFile)
                val syncStore = FileSyncStore(
                    dir = dir,
                    overlays = overlays,
                    imported = imported,
                    history = history,
                    assets = store,
                    voices = voices,
                    preferences = prefs,
                )
                val session = BoardSession(
                    repository = repository,
                    speaker = speaker,
                    settings = prefs.read().messageBar,
                    preferences = prefs,
                    overlays = overlays,
                    history = history,
                    imported = imported,
                    assetStore = store,
                    voices = voices,
                    recents = FileRecentsStore(File(dir, "recents.json")),
                    cardApi = cards,
                    syncStore = syncStore,
                    phrases = com.davidgeorgehope.hopesvoice.data.FileQuickPhrasesStore(File(dir, "phrases.json")),
                )
                return ProfileRuntime(session = session, images = images, syncStore = syncStore)
            }
            val runtime = stack(profiles.active)
            val model = BoardViewModel(
                session = runtime.session,
                imageCache = runtime.images,
                caregiver = caregiver,
                profiles = profiles,
                rebuild = ::stack,
                help = CaregiverHelp(FileCaregiverHelpStore(File(root, "caregiver-help.json"))),
                tokenStore = tokenStore,
                baseUrl = baseUrl,
                httpClient = client,
            )
            model.attachSync(runtime.syncStore)
            return model as T
        }
    }
}
