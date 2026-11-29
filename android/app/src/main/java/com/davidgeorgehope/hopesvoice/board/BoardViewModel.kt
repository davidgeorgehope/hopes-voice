package com.davidgeorgehope.hopesvoice.board

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BundledFixtures
import com.davidgeorgehope.hopesvoice.data.FallbackBoardRepository
import com.davidgeorgehope.hopesvoice.data.FolderCard
import com.davidgeorgehope.hopesvoice.speech.Speaker
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class BoardViewModel(
    private val session: BoardSession,
) : ViewModel() {
    private val _state = MutableStateFlow(session.state)
    val state: StateFlow<BoardUiState> = _state.asStateFlow()

    init {
        refreshHome()
    }

    fun refreshHome() {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { session.loadHome() }
            _state.value = session.state
        }
    }

    fun onTap(item: BoardItem) {
        when (item) {
            is BoardItem.Word -> {
                session.tapWord(item.card)
                _state.value = session.state
            }
            is BoardItem.Folder -> openFolder(item.folder)
        }
    }

    fun openFolder(folder: FolderCard) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) { session.openFolder(folder) }
            _state.value = session.state
        }
    }

    fun goHome() {
        refreshHome()
    }

    fun speakBar() {
        session.speakBar()
        _state.value = session.state
    }

    fun tapBar() {
        session.tapBar()
        _state.value = session.state
    }

    fun backspace() {
        session.backspace()
        _state.value = session.state
    }

    fun clear() {
        session.clear()
        _state.value = session.state
    }

    class Factory(
        private val baseUrl: String,
        private val speaker: Speaker,
    ) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T {
            val repository = FallbackBoardRepository(
                api = ApiBoardRepository(baseUrl = baseUrl),
                fixture = BundledFixtures.repository(),
            )
            return BoardViewModel(BoardSession(repository = repository, speaker = speaker)) as T
        }
    }
}
