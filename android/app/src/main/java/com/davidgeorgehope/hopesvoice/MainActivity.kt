package com.davidgeorgehope.hopesvoice

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.davidgeorgehope.hopesvoice.board.BoardViewModel
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.speech.AndroidTtsSpeaker
import com.davidgeorgehope.hopesvoice.ui.BoardScreen
import com.davidgeorgehope.hopesvoice.ui.theme.HopesVoiceTheme

class MainActivity : ComponentActivity() {
    private lateinit var speaker: AndroidTtsSpeaker

    private val viewModel: BoardViewModel by viewModels {
        BoardViewModel.Factory(
            baseUrl = baseUrl(),
            speaker = speaker,
            filesDir = filesDir,
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        speaker = AndroidTtsSpeaker(this)
        enableEdgeToEdge()
        setContent {
            HopesVoiceTheme {
                val state by viewModel.state.collectAsStateWithLifecycle()
                BoardScreen(
                    state = state,
                    onTapItem = viewModel::onTap,
                    onSpeak = viewModel::speakBar,
                    onTapBar = viewModel::tapBar,
                    onBackspace = viewModel::backspace,
                    onClear = viewModel::clear,
                    onHome = viewModel::goHome,
                    onRequestUnlock = viewModel::requestUnlock,
                    onSubmitPIN = viewModel::submitPIN,
                    onCancelPIN = viewModel::cancelPIN,
                    onLock = viewModel::lock,
                    onStartSetPIN = viewModel::startSetPIN,
                    onSetPIN = viewModel::setPIN,
                    onCancelSetPIN = viewModel::cancelSetPIN,
                    onClearPIN = viewModel::clearPIN,
                    onOpenProfiles = viewModel::openProfiles,
                    onCloseProfiles = viewModel::closeProfiles,
                    onSwitchProfile = viewModel::switchProfile,
                    onAddProfile = viewModel::addProfile,
                    onDuplicateProfile = viewModel::duplicateProfile,
                    onDeleteProfile = viewModel::deleteProfile,
                    onRenameProfile = viewModel::renameProfile,
                    onGoBack = viewModel::goBack,
                    onToggleEditing = viewModel::toggleEditing,
                    onOpenHistory = viewModel::openHistory,
                    onCloseHistory = viewModel::closeHistory,
                    onReplayHistory = viewModel::replayHistory,
                    onClearHistory = viewModel::clearHistory,
                    onOpenSettings = viewModel::openSettings,
                    onCloseSettings = viewModel::closeSettings,
                    onHoldToSelect = viewModel::setHoldToSelect,
                    onIgnoreRepeat = viewModel::setIgnoreRepeat,
                    onAfterWordDefault = viewModel::setAfterWordDefault,
                    onKeepHistory = viewModel::setKeepHistory,
                    onCloseEditor = viewModel::closeEditor,
                    onSaveEditor = viewModel::saveEditor,
                    onHideEditor = viewModel::hideEditorItem,
                    onDeleteEditor = viewModel::deleteEditorItem,
                    onMoveEditor = viewModel::moveEditorItem,
                    onOpenEditorFolder = viewModel::openEditorFolder,
                    onAddWord = viewModel::addWord,
                    onAddFolder = viewModel::addFolder,
                )
            }
        }
    }

    override fun onDestroy() {
        if (isFinishing) speaker.shutdown()
        super.onDestroy()
    }

    private fun baseUrl(): String {
        val extra = intent?.getStringExtra(API_BASE_URL_EXTRA)
        if (!extra.isNullOrBlank()) return extra.trimEnd('/')
        val argument = intent?.getStringExtra("APIBaseURL")
        if (!argument.isNullOrBlank()) return argument.trimEnd('/')
        return ApiBoardRepository.PRODUCTION_BASE_URL
    }

    companion object {
        const val API_BASE_URL_EXTRA = "API_BASE_URL"
    }
}
