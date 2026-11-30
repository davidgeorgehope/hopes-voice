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
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.AssetStore
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.data.ImageCache
import com.davidgeorgehope.hopesvoice.data.OkHttpGetter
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

    init {
        refreshHome()
    }

    fun refreshHome() {
        loadThenWarm { session.loadHome() }
    }

    fun onTap(item: BoardItem) {
        when (item) {
            is BoardItem.Word -> {
                session.tapWord(item.card)
                publish()
            }
            is BoardItem.Folder -> openFolder(item.folder)
        }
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
        publish()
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
                val store = AssetStore(profiles.directoryFor(profile))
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
                return BoardSession(repository = repository, speaker = speaker) to images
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
