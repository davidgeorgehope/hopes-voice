package com.davidgeorgehope.hopesvoice.board

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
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
    private val session: BoardSession,
    private val imageCache: ImageCache? = null,
) : ViewModel() {
    private val _state = MutableStateFlow(session.state)
    val state: StateFlow<BoardUiState> = _state.asStateFlow()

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

    private fun publish() {
        _state.value = session.state.copy(imagePaths = currentImagePaths())
    }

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
        private val cacheDir: File,
    ) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T {
            val store = AssetStore(cacheDir)
            val client = ApiBoardRepository.defaultClient()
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
            return BoardViewModel(
                session = BoardSession(repository = repository, speaker = speaker),
                imageCache = images,
            ) as T
        }
    }
}
