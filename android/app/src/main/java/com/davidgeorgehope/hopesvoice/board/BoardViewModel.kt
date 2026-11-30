package com.davidgeorgehope.hopesvoice.board

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverCopy
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode
import com.davidgeorgehope.hopesvoice.caregiver.FilePINStore
import com.davidgeorgehope.hopesvoice.caregiver.KidProfile
import com.davidgeorgehope.hopesvoice.caregiver.LegacyCacheMigration
import com.davidgeorgehope.hopesvoice.caregiver.ProfileStore
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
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
import com.davidgeorgehope.hopesvoice.data.ProfilePreferences
import com.davidgeorgehope.hopesvoice.speech.Speaker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

class BoardViewModel(
    private var session: BoardSession,
    private var imageCache: ImageCache? = null,
    private val caregiver: CaregiverMode,
    private val profiles: ProfileStore,
    private val rebuild: (KidProfile) -> Pair<BoardSession, ImageCache>,
) : ViewModel() {
    private val _state = MutableStateFlow(decorate(session.state))
    val state: StateFlow<BoardUiState> = _state.asStateFlow()

    private var showProfiles: Boolean = false
    private var settingPIN: Boolean = false
    private var isEditing: Boolean = false
    private var showHistory: Boolean = false
    private var showSettings: Boolean = false
    private var editorItem: BoardItem? = null

    init {
        refreshHome()
    }

    fun refreshHome() {
        loadThenWarm { session.loadHome() }
    }

    fun onTap(item: BoardItem) {
        if (isEditing && caregiver.isCaregiver) {
            editorItem = item
            showHistory = false
            showSettings = false
            publish()
            return
        }
        if (!session.acceptTouch()) return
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

    fun goBack() {
        loadThenWarm { session.goBack() }
    }

    fun openFolder(folder: FolderCard) {
        loadThenWarm { session.openFolder(folder) }
    }

    fun goHome() {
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
        publish()
    }

    fun submitPIN(pin: String) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { caregiver.submitPIN(pin) }
            publish()
        }
    }

    fun cancelPIN() {
        caregiver.cancelPIN()
        publish()
    }

    fun lock() {
        caregiver.lock()
        showProfiles = false
        settingPIN = false
        isEditing = false
        showHistory = false
        showSettings = false
        editorItem = null
        session.setEditing(false)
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

    fun importBoardJson(text: String, sidecarDir: File? = null) {
        if (!caregiver.isCaregiver) return
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                try {
                    session.importBoard(BoardImport.decodeAndValidate(text), sidecarDir)
                    session.loadHome()
                } catch (_: Exception) {
                    // session.importError already holds the reason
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

    fun addFolder(name: String) {
        if (!caregiver.isCaregiver) return
        session.editor.addFolder(name, session.state.folderId)
        publish()
        loadThenWarm { session.reloadVisibleBoard() }
    }

    fun openEditorFolder() {
        val folder = (editorItem as? BoardItem.Folder)?.folder ?: return
        editorItem = null
        isEditing = false
        session.setEditing(false)
        openFolder(folder)
    }

    private fun bindActiveProfile() {
        val (newSession, newCache) = rebuild(profiles.active)
        session = newSession
        imageCache = newCache
        loadThenWarm { session.loadHome() }
    }

    private fun publish() {
        _state.value = decorate(session.state)
    }

    private fun decorate(board: BoardUiState): BoardUiState =
        board.copy(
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
        )

    private fun currentImagePaths(): Map<String, String> {
        val cache = imageCache ?: return emptyMap()
        val slugs = session.state.items.map { it.slug } +
            session.state.strip.chips.map { it.card.slug }
        return cache.pathsFor(slugs)
    }

    private fun loadThenWarm(block: suspend () -> Unit) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { block() }
            publish()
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
            }
            publish()
        }
    }

    class Factory(
        private val baseUrl: String,
        private val speaker: Speaker,
        private val filesDir: File,
    ) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T {
            val root = File(filesDir, "hopesvoice")
            val profiles = ProfileStore(root)
            LegacyCacheMigration.migrate(
                legacyCache = File(filesDir, "hopesvoice-cache"),
                profiles = profiles,
            )
            val caregiver = CaregiverMode(
                pinStore = FilePINStore(File(root, "caregiver-pin")),
                attemptsFile = File(root, "caregiver-pin-attempts"),
            )
            val client = ApiBoardRepository.defaultClient()
            fun stack(profile: KidProfile): Pair<BoardSession, ImageCache> {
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
                return BoardSession(
                    repository = repository,
                    speaker = speaker,
                    settings = prefs.read().messageBar,
                    preferences = prefs,
                    overlays = FileBoardOverlayStore(File(dir, "overlays.json")),
                    history = FileMessageHistoryStore(File(dir, "history.json")),
                    imported = FileImportedBoardStore(File(dir, "import.json")),
                    assetStore = store,
                ) to images
            }
            val (session, images) = stack(profiles.active)
            return BoardViewModel(
                session = session,
                imageCache = images,
                caregiver = caregiver,
                profiles = profiles,
                rebuild = ::stack,
            ) as T
        }
    }
}
