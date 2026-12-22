package com.davidgeorgehope.hopesvoice

import android.os.Bundle
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.lifecycle.lifecycleScope
import com.davidgeorgehope.hopesvoice.diag.BurstDriver
import com.davidgeorgehope.hopesvoice.diag.LaunchHooks
import com.davidgeorgehope.hopesvoice.diag.PerfTrace
import com.davidgeorgehope.hopesvoice.diag.SpeakTrace
import com.davidgeorgehope.hopesvoice.diag.TracingSpeaker
import com.davidgeorgehope.hopesvoice.speech.Speaker
import android.view.ViewTreeObserver
import kotlinx.coroutines.launch
import java.io.File
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.davidgeorgehope.hopesvoice.board.BoardViewModel
import com.davidgeorgehope.hopesvoice.data.ApiBoardRepository
import com.davidgeorgehope.hopesvoice.data.SwitchScanner
import com.davidgeorgehope.hopesvoice.speech.AndroidTtsSpeaker
import com.davidgeorgehope.hopesvoice.ui.BoardScreen
import com.davidgeorgehope.hopesvoice.ui.theme.HopesVoiceTheme

class MainActivity : ComponentActivity() {
    private lateinit var speaker: AndroidTtsSpeaker
    private var pendingWrite: String? = null
    private val hooks: LaunchHooks by lazy { LaunchHooks.from(intent, BuildConfig.TEST_HOOKS) }
    private val voice: Speaker by lazy { if (hooks.enabled) TracingSpeaker(speaker) else speaker }

    private val viewModel: BoardViewModel by viewModels {
        BoardViewModel.Factory(
            baseUrl = baseUrl(),
            speaker = voice,
            filesDir = filesDir,
            openStarterFile = { name ->
                try { assets.open("${com.davidgeorgehope.hopesvoice.data.StarterPack.DIR}/$name") } catch (_: java.io.IOException) { null }
            },
        )
    }

    private val openBoard = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@registerForActivityResult
        val text = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.readText() ?: return@registerForActivityResult
        viewModel.importBoardJson(text)
    }

    private val openBoardFolder = registerForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri == null) return@registerForActivityResult
        lifecycleScope.launch {
            val dir = File(cacheDir, "board-folder-import")
            val board = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                runCatching { com.davidgeorgehope.hopesvoice.data.BoardFolderImport.copyTree(contentResolver, uri, dir) }.getOrNull()
            }
            if (board == null) {
                android.widget.Toast.makeText(this@MainActivity, "No board file (.json) in that folder", android.widget.Toast.LENGTH_LONG).show()
                return@launch
            }
            viewModel.importBoardJson(board.readText(Charsets.UTF_8), dir, deleteSidecarAfter = true)
        }
    }

    private val openFolder = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@registerForActivityResult
        val text = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.readText() ?: return@registerForActivityResult
        viewModel.importFolderJson(text)
    }

    private val createFile = registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        val text = pendingWrite
        pendingWrite = null
        if (uri == null || text == null) return@registerForActivityResult
        contentResolver.openOutputStream(uri)?.use { stream ->
            stream.write(text.toByteArray(Charsets.UTF_8))
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        speaker = AndroidTtsSpeaker(this)
        if (hooks.enabled) startTestHooks(fresh = savedInstanceState == null)
        enableEdgeToEdge()
        setContent {
            HopesVoiceTheme {
                val state by viewModel.state.collectAsStateWithLifecycle()
                if (PerfTrace.enabled) {
                    val chips = state.strip.chips.size
                    val folder = state.folderId
                    androidx.compose.runtime.LaunchedEffect(chips) { PerfTrace.shown("tap-shown") }
                    androidx.compose.runtime.LaunchedEffect(folder) { PerfTrace.shown("nav-shown") }
                }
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
                    onMultiEdit = viewModel::multiEdit,
                    onCopyToProfile = viewModel::copyItemsToProfile,
                    onOpenHistory = viewModel::openHistory,
                    onOpenPhrases = viewModel::openPhrases,
                    folderGridSize = viewModel::folderGridSize,
                    onFolderGridColumns = viewModel::setFolderGridColumns,
                    onFolderGridRows = viewModel::setFolderGridRows,
                    onFolderGridReset = viewModel::clearFolderGridSize,
                    onClosePhrases = viewModel::closePhrases,
                    onSayPhrase = viewModel::speakPhrase,
                    onPhraseToBar = viewModel::addPhraseToMessageBar,
                    onSavePhrase = viewModel::saveQuickPhrase,
                    onDeletePhrase = viewModel::deleteQuickPhrase,
                    messageBarText = viewModel::messageBarText,
                    phrasePictures = viewModel::phrasePictures,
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
                    folderLinks = viewModel::folderLinkChoices,
                    onOpenSearch = viewModel::openSearch,
                    onCloseSearch = viewModel::closeSearch,
                    onSearch = viewModel::search,
                    onPickSearchHit = viewModel::pickSearchHit,
                    onCancelGuide = viewModel::cancelGuide,
                    onColorMode = viewModel::setColorMode,
                    onWordTypeColor = viewModel::setWordTypeColor,
                    onVoice = viewModel::setVoice,
                    autoLockMinutes = viewModel::autoLockMinutes,
                    onAutoLockMinutes = viewModel::setAutoLockMinutes,
                    onTryVoice = viewModel::tryVoice,
                    voiceChoices = viewModel::voiceChoices,
                    onStandardWordTypeColors = viewModel::useStandardWordTypeColors,
                    onBoardBackground = viewModel::setBoardBackground,
                    onMessageBarStyle = viewModel::setMessageBarStyle,
                    onMessageBar = viewModel::setMessageBar,
                    onContentMode = viewModel::setContentMode,
                    onWordAbovePicture = viewModel::setWordAbovePicture,
                    onTextSize = viewModel::setTextSize,
                    onChildCanSearch = viewModel::setChildCanSearch,
                    onImportBoard = { openBoard.launch(arrayOf("application/json", "text/*", "*/*")) },
                    onImportBoardFolder = { openBoardFolder.launch(null) },
                    onExportBoard = {
                        pendingWrite = viewModel.exportBoardJson()
                        createFile.launch(viewModel.exportBoardFileName())
                    },
                    onImportFolder = { openFolder.launch(arrayOf("application/json", "text/*", "*/*")) },
                    onExportFolder = {
                        val exported = viewModel.exportFolderJson()
                        if (exported != null) {
                            pendingWrite = exported.second
                            createFile.launch(exported.first)
                        }
                    },
                    onRemoveImport = viewModel::removeImportedBoard,
                    onOpenKeyboard = viewModel::openKeyboard,
                    onCloseKeyboard = viewModel::closeKeyboard,
                    onTypeKey = viewModel::typeIntoKeyboard,
                    onBackspaceKeyboard = viewModel::backspaceKeyboard,
                    onClearKeyboard = viewModel::clearKeyboard,
                    onSpeakTyped = viewModel::speakTyped,
                    onAddTypedToBar = viewModel::addTypedToBar,
                    onAcceptSuggestion = viewModel::acceptKeyboardSuggestion,
                    onLongPressItem = viewModel::onLongPress,
                    onLongPressChip = viewModel::onLongPressChip,
                    onPickForm = viewModel::pickForm,
                    onCloseForms = viewModel::closeForms,
                    onSetPendingVolume = viewModel::setPendingVolume,
                    onPreviousPage = { viewModel.setPage(viewModel.state.value.page - 1) },
                    onNextPage = { viewModel.setPage(viewModel.state.value.page + 1) },
                    onSetViewportWide = viewModel::setViewportWide,
                    onWordFormKinds = viewModel::setWordFormKinds,
                    onVerbFormLevel = viewModel::setVerbFormLevel,
                    onTypingSpeak = viewModel::setTypingSpeak,
                    onPaging = viewModel::setPaging,
                    onGridColumns = viewModel::setGridColumns,
                    onGridRows = viewModel::setGridRows,
                    onShowMessageVolume = viewModel::setShowMessageVolume,
                    onSaveRecording = { bytes ->
                        viewModel.state.value.editor?.let { viewModel.saveRecordedVoice(it.slug, bytes) }
                    },
                    onSavePicture = { bytes ->
                        viewModel.state.value.editor?.let { viewModel.saveButtonPicture(it.slug, bytes) }
                    },
                    searchPictures = viewModel::pictureSearch,
                    onUsePicture = { card ->
                        viewModel.state.value.editor?.let { viewModel.useButtonPictureFrom(it.slug, card) }
                    },
                    onButtonColor = { hex ->
                        viewModel.state.value.editor?.let { viewModel.setButtonColor(it.slug, hex) }
                    },
                    onClearRecording = {
                        viewModel.state.value.editor?.let { viewModel.clearRecordedVoice(it.slug) }
                    },
                    onPlayRecording = {
                        viewModel.state.value.editor?.let { viewModel.previewRecordedVoice(it.slug) }
                    },
                    onTapRecent = viewModel::tapRecent,
                    onShowRecents = viewModel::setShowRecents,
                    onStarterBoard = viewModel::setStarterBoard,
                    onShowMoreWords = viewModel::showAFewMoreWords,
                    onSwitchScan = viewModel::setSwitchScan,
                    onOpenScanSetup = viewModel::openScanSetup,
                    onCloseScanSetup = viewModel::closeScanSetup,
                    onSaveScanSetup = viewModel::saveScanSetup,
                    onScanKey = viewModel::handleScanKey,
                    onToggleChecklist = viewModel::toggleChecklistItem,
                    onSkipChecklist = viewModel::skipChecklist,
                    onDismissChecklist = viewModel::dismissChecklistForGood,
                    onOpenHelp = viewModel::openHelp,
                    onCloseHelp = viewModel::closeHelp,
                    onDismissHint = viewModel::dismissHint,
                    onSuppressHint = viewModel::suppressHint,
                    onStartPinning = { startPinning() },
                    onStartVoiceAdd = viewModel::startVoiceAdd,
                    onVoiceTranscript = viewModel::onVoiceTranscript,
                    onVoiceListenEnded = viewModel::onVoiceListenEnded,
                    onVoiceError = viewModel::onVoiceError,
                    onVoiceConfirmWord = viewModel::setVoiceConfirmWord,
                    onConfirmVoiceAdd = viewModel::confirmVoiceAdd,
                    onCancelVoiceAdd = viewModel::cancelVoiceConfirm,
                    onSetSyncToken = viewModel::setSyncToken,
                    onClearSyncToken = viewModel::clearSyncToken,
                    onSyncNow = viewModel::syncNow,
                    onSyncsMessageHistory = viewModel::setSyncsMessageHistory,
                )
            }
        }
    }

    /** Any touch counts as caregiver activity for auto-lock (#166). */
    override fun dispatchTouchEvent(ev: android.view.MotionEvent): Boolean {
        viewModel.noteTouch()
        return super.dispatchTouchEvent(ev)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN) {
            val name = SwitchScanner.keyNameFromKeyCode(event.keyCode, event.unicodeChar)
            if (name != null && viewModel.handleScanKey(name)) return true
        }
        return super.dispatchKeyEvent(event)
    }

    /** Debug and perf builds only (see [LaunchHooks]): the speak log, the speed trace, and launch-time board setup. */
    private fun startTestHooks(fresh: Boolean) {
        val base = getExternalFilesDir(null) ?: filesDir
        SpeakTrace.file = File(base, "speak.log")
        if (hooks.perf) {
            PerfTrace.enable(watchBlocks = hooks.hangWatch)
            val decor = window.decorView
            decor.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
                override fun onPreDraw(): Boolean {
                    decor.viewTreeObserver.removeOnPreDrawListener(this)
                    PerfTrace.launchAppeared()
                    return true
                }
            })
        }
        if (!fresh) return
        if (hooks.clearImportedBoard) viewModel.clearImportFromLaunch()
        hooks.starterBoard?.let { viewModel.applyStarterFromLaunch(it, hooks.notReady ?: com.davidgeorgehope.hopesvoice.data.NotReadyStyle.COMING_SOON) }
        hooks.boardFile(base)?.takeIf { it.isFile }?.let { file ->
            viewModel.importBoardFromLaunch(file.readText(Charsets.UTF_8), file.parentFile)
        }
        if (hooks.burstRounds > 0) {
            @Suppress("DEPRECATION")
            val hz = windowManager.defaultDisplay.refreshRate
            lifecycleScope.launch { BurstDriver.run(viewModel, hooks.burstRounds, hz) }
        }
    }

    private fun startPinning() {
        try {
            startLockTask()
        } catch (_: Exception) {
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
