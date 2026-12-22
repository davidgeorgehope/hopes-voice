package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.ui.graphics.luminance
import androidx.compose.foundation.layout.size
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.draw.alpha
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.runtime.key
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import com.davidgeorgehope.hopesvoice.board.CoreWords
import com.davidgeorgehope.hopesvoice.data.BoundedCache
import com.davidgeorgehope.hopesvoice.data.TileLayout
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.KioskGuidance
import com.davidgeorgehope.hopesvoice.data.SwitchScanSettings
import com.davidgeorgehope.hopesvoice.data.ChecklistItem
import com.davidgeorgehope.hopesvoice.data.WordForms
import com.davidgeorgehope.hopesvoice.data.TypingSpeakSettings
import com.davidgeorgehope.hopesvoice.data.MessageVolume
import com.davidgeorgehope.hopesvoice.data.MessageChip
import com.davidgeorgehope.hopesvoice.data.GridSize
import com.davidgeorgehope.hopesvoice.data.BoardPaging
import androidx.compose.runtime.LaunchedEffect
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.SearchHit
import com.davidgeorgehope.hopesvoice.data.ButtonContentMode
import com.davidgeorgehope.hopesvoice.data.ButtonTextSize
import com.davidgeorgehope.hopesvoice.data.ColorMode
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Cream
import com.davidgeorgehope.hopesvoice.ui.theme.FolderFill
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

/**
 * Board shell: message bar at the top (Speak, Backspace, Clear), optional Home
 * when a folder is open, then a grid of core words and folders. Long-press the
 * title to unlock caregiver tools; kid mode stays a simple board.
 *
 * Home uses six columns so core-word rows stay in a fixed order on every device.
 * Inside a folder the grid uses the profile's column and row setting (2 to 8),
 * or four by six on a tablet and three by four on a phone when the setting is Auto.
 * Home core words stay six columns so motor memory is unchanged.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun BoardScreen(
    state: BoardUiState,
    onTapItem: (BoardItem) -> Unit,
    onSpeak: () -> Unit,
    onTapBar: () -> Unit,
    onBackspace: () -> Unit,
    onClear: () -> Unit,
    onHome: () -> Unit,
    onRequestUnlock: () -> Unit = {},
    onSubmitPIN: (String) -> Unit = {},
    onCancelPIN: () -> Unit = {},
    onLock: () -> Unit = {},
    onStartSetPIN: () -> Unit = {},
    onSetPIN: (String) -> Unit = {},
    onCancelSetPIN: () -> Unit = {},
    onClearPIN: () -> Unit = {},
    onOpenProfiles: () -> Unit = {},
    onCloseProfiles: () -> Unit = {},
    onSwitchProfile: (String) -> Unit = {},
    onAddProfile: () -> Unit = {},
    onDuplicateProfile: (String) -> Unit = {},
    onDeleteProfile: (String) -> Unit = {},
    onRenameProfile: (String, String) -> Unit = { _, _ -> },
    onGoBack: () -> Unit = {},
    onToggleEditing: () -> Unit = {},
    onMultiEdit: (com.davidgeorgehope.hopesvoice.board.MultiEditAction) -> Unit = {},
    onCopyToProfile: (String) -> Unit = {},
    onOpenHistory: () -> Unit = {},
    onOpenPhrases: () -> Unit = {},
    folderGridSize: () -> com.davidgeorgehope.hopesvoice.data.FolderGridSize? = { null },
    onFolderGridColumns: (Int) -> Unit = {},
    onFolderGridRows: (Int) -> Unit = {},
    onFolderGridReset: () -> Unit = {},
    onClosePhrases: () -> Unit = {},
    onSayPhrase: (String) -> Unit = {},
    onPhraseToBar: (String) -> Unit = {},
    onSavePhrase: (String) -> Boolean = { false },
    onDeletePhrase: (String) -> Unit = {},
    messageBarText: () -> String = { "" },
    phrasePictures: (String) -> List<com.davidgeorgehope.hopesvoice.data.WordCard> = { emptyList() },
    onCloseHistory: () -> Unit = {},
    onReplayHistory: (MessageHistoryItem) -> Unit = {},
    onClearHistory: () -> Unit = {},
    onOpenSettings: () -> Unit = {},
    onCloseSettings: () -> Unit = {},
    onHoldToSelect: (Double) -> Unit = {},
    onIgnoreRepeat: (Double) -> Unit = {},
    onAfterWordDefault: (AfterWord) -> Unit = {},
    onKeepHistory: (Boolean) -> Unit = {},
    onCloseEditor: () -> Unit = {},
    onSaveEditor: (String, String, String?) -> Unit = { _, _, _ -> },
    onHideEditor: () -> Unit = {},
    onDeleteEditor: () -> Unit = {},
    onMoveEditor: (Int) -> Unit = {},
    onOpenEditorFolder: () -> Unit = {},
    onAddWord: (String) -> Unit = {},
    onAddFolder: (String, String?) -> Unit = { _, _ -> },
    folderLinks: () -> List<com.davidgeorgehope.hopesvoice.data.FolderLinkChoice> = { emptyList() },
    onOpenSearch: () -> Unit = {},
    onCloseSearch: () -> Unit = {},
    onSearch: (String) -> Unit = {},
    onPickSearchHit: (SearchHit) -> Unit = {},
    onCancelGuide: () -> Unit = {},
    onColorMode: (ColorMode) -> Unit = {},
    onWordTypeColor: (com.davidgeorgehope.hopesvoice.data.WordClass, String) -> Unit = { _, _ -> },
    onVoice: (com.davidgeorgehope.hopesvoice.data.VoiceSettings) -> Unit = {},
    autoLockMinutes: () -> Int = { 0 },
    onAutoLockMinutes: (Int) -> Unit = {},
    onTryVoice: () -> Unit = {},
    voiceChoices: () -> List<com.davidgeorgehope.hopesvoice.data.VoiceOption> = { emptyList() },
    onStandardWordTypeColors: () -> Unit = {},
    onBoardBackground: (String) -> Boolean = { false },
    onMessageBarStyle: (com.davidgeorgehope.hopesvoice.data.MessageBarStyle) -> Unit = {},
    onMessageBar: (com.davidgeorgehope.hopesvoice.data.MessageBarSettings) -> Unit = {},
    onContentMode: (ButtonContentMode) -> Unit = {},
    onWordAbovePicture: (Boolean) -> Unit = {},
    onTextSize: (ButtonTextSize) -> Unit = {},
    onChildCanSearch: (Boolean) -> Unit = {},
    onImportBoard: () -> Unit = {},
    onImportBoardFolder: () -> Unit = {},
    onExportBoard: () -> Unit = {},
    onImportFolder: () -> Unit = {},
    onExportFolder: () -> Unit = {},
    onRemoveImport: () -> Unit = {},
    onOpenKeyboard: () -> Unit = {},
    onCloseKeyboard: () -> Unit = {},
    onTypeKey: (String) -> Unit = {},
    onBackspaceKeyboard: () -> Unit = {},
    onClearKeyboard: () -> Unit = {},
    onSpeakTyped: () -> Unit = {},
    onAddTypedToBar: () -> Unit = {},
    onAcceptSuggestion: (String) -> Unit = {},
    onLongPressItem: (BoardItem) -> Unit = {},
    onLongPressChip: (MessageChip) -> Unit = {},
    onPickForm: (String) -> Unit = {},
    onCloseForms: () -> Unit = {},
    onSetPendingVolume: (MessageVolume) -> Unit = {},
    onPreviousPage: () -> Unit = {},
    onNextPage: () -> Unit = {},
    onSetViewportWide: (Boolean) -> Unit = {},
    onWordFormKinds: (WordForms.Kinds) -> Unit = {},
    onVerbFormLevel: (WordForms.VerbLevel) -> Unit = {},
    onTypingSpeak: (TypingSpeakSettings) -> Unit = {},
    onPaging: (BoardPaging) -> Unit = {},
    onGridColumns: (Int) -> Unit = {},
    onGridRows: (Int) -> Unit = {},
    onShowMessageVolume: (Boolean) -> Unit = {},
    onSaveRecording: (ByteArray) -> Unit = {},
    onSavePicture: (ByteArray) -> Unit = {},
    searchPictures: (String) -> List<Pair<com.davidgeorgehope.hopesvoice.data.WordCard, String?>> = { emptyList() },
    onUsePicture: (com.davidgeorgehope.hopesvoice.data.WordCard) -> Unit = {},
    onButtonColor: (String?) -> Unit = {},
    onClearRecording: () -> Unit = {},
    onPlayRecording: () -> Unit = {},
    onTapRecent: (BoardItem) -> Unit = {},
    onShowRecents: (Boolean) -> Unit = {},
    onStarterBoard: (com.davidgeorgehope.hopesvoice.data.StarterBoard, com.davidgeorgehope.hopesvoice.data.NotReadyStyle) -> Unit = { _, _ -> },
    onShowMoreWords: () -> Unit = {},
    onSwitchScan: (SwitchScanSettings) -> Unit = {},
    onOpenScanSetup: () -> Unit = {},
    onCloseScanSetup: () -> Unit = {},
    onSaveScanSetup: (SwitchScanSettings) -> Unit = {},
    onScanKey: (String) -> Boolean = { false },
    onToggleChecklist: (ChecklistItem) -> Unit = {},
    onSkipChecklist: () -> Unit = {},
    onDismissChecklist: () -> Unit = {},
    onOpenHelp: () -> Unit = {},
    onCloseHelp: () -> Unit = {},
    onDismissHint: () -> Unit = {},
    onSuppressHint: () -> Unit = {},
    onStartPinning: () -> Unit = {},
    onStartVoiceAdd: () -> Unit = {},
    onVoiceTranscript: (String) -> Unit = {},
    onVoiceListenEnded: () -> Unit = {},
    onVoiceError: (String) -> Unit = {},
    onVoiceConfirmWord: (String) -> Unit = {},
    onConfirmVoiceAdd: () -> Unit = {},
    onCancelVoiceAdd: () -> Unit = {},
    onSetSyncToken: (String) -> Unit = {},
    onClearSyncToken: () -> Unit = {},
    onSyncNow: () -> Unit = {},
    onSyncsMessageHistory: (Boolean) -> Unit = {},
) {
    var adding by remember { mutableStateOf<String?>(null) }
    val canvas = androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor("#${state.boardBackgroundHex}"))
    val onCanvas = if (canvas.luminance() < 0.4f) androidx.compose.ui.graphics.Color.White else Ink
    Box(modifier = Modifier.fillMaxSize().background(canvas)) {
    ProvideSheetLook(SheetLook.forBoard(state.boardBackgroundHex)) {
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides onCanvas) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .safeDrawingPadding()
            .padding(horizontal = if (androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp < TileLayout.COMPACT_BELOW) TileLayout.GRID_PADDING.dp else 12.dp, vertical = 8.dp)
            .testTag("boardScreen"),
    ) {
        Text(
            text = state.title,
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            color = onCanvas,
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 4.dp)
                .combinedClickable(onClick = {}, onLongClick = onRequestUnlock)
                .testTag("boardTitle")
                .semantics {
                    contentDescription = "Hope's Voice. Long press for caregiver mode."
                },
        )
        CaregiverToolbar(
            state = state,
            onOpenProfiles = onOpenProfiles,
            onStartSetPIN = onStartSetPIN,
            onClearPIN = onClearPIN,
            onLock = onLock,
            onToggleEditing = onToggleEditing,
            onOpenHistory = onOpenHistory,
            onOpenSettings = onOpenSettings,
            onOpenSearch = onOpenSearch,
            onOpenKeyboard = onOpenKeyboard,
            onOpenHelp = onOpenHelp,
            onStartVoiceAdd = onStartVoiceAdd,
            onVoiceTranscript = onVoiceTranscript,
            onVoiceListenEnded = onVoiceListenEnded,
            onVoiceError = onVoiceError,
        )
        if (state.isCaregiver && !state.voiceError.isNullOrBlank()) {
            Text(
                text = state.voiceError ?: "",
                color = Ink.copy(alpha = 0.75f),
                fontSize = 14.sp,
                modifier = Modifier.padding(bottom = 4.dp).testTag("voiceAddStatus"),
            )
        }
        if (state.isCaregiver) {
            TextButton(onClick = onOpenPhrases, modifier = Modifier.testTag("openPhrases")) { Text("Phrases") }
        }
        if (!state.isCaregiver) {
            Row {
                TextButton(onClick = onOpenPhrases, modifier = Modifier.testTag("openPhrases")) { Text("Phrases") }
                if (state.keepMessageHistory) {
                    TextButton(
                        onClick = onOpenHistory,
                        modifier = Modifier.testTag("kidHistoryButton"),
                    ) { Text("History") }
                }
                if (state.childCanSearch) {
                    TextButton(
                        onClick = onOpenSearch,
                        modifier = Modifier.testTag("kidSearchButton"),
                    ) { Text("Search") }
                }
                TextButton(
                    onClick = onOpenKeyboard,
                    modifier = Modifier.testTag("kidKeyboardButton"),
                ) { Text("Keyboard") }
            }
        }
        when (state.source) {
            BoardSource.FIXTURE -> Text(
                text = "Using the built-in starter board (offline or the server did not answer).",
                style = MaterialTheme.typography.bodySmall,
                color = Ink.copy(alpha = 0.7f),
                modifier = Modifier.testTag("fixtureBanner"),
            )
            BoardSource.CACHE -> Text(
                text = "Showing the last board saved on this device (offline).",
                style = MaterialTheme.typography.bodySmall,
                color = Ink.copy(alpha = 0.7f),
                modifier = Modifier.testTag("cacheBanner"),
            )
            BoardSource.API -> Unit
            BoardSource.IMPORTED -> Text(
                text = "Showing a board imported onto this profile. Removing it restores the live or saved board.",
                style = MaterialTheme.typography.bodySmall,
                color = Ink.copy(alpha = 0.7f),
                modifier = Modifier.testTag("importedBanner"),
            )
        }
        MessageBarRow(
            state = state,
            onSpeak = onSpeak,
            onTapBar = onTapBar,
            onBackspace = onBackspace,
            onClear = onClear,
            onLongPressChip = onLongPressChip,
            onSetPendingVolume = onSetPendingVolume,
            scanHighlightId = state.scanHighlightId,
        )
        // As iOS: while a starter preset has more to reveal, a caregiver can grow Home from the board itself (#172).
        if (state.isCaregiver && state.isHome && state.canShowMoreWords && !state.usesImportedBoard) {
            Button(
                onClick = onShowMoreWords,
                modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp).testTag("showMoreWords"),
            ) { Text("Show a few more words", fontWeight = FontWeight.Bold) }
        }
        if (state.isCaregiver && state.hintText != null) {
            HintBanner(text = state.hintText!!, onDismiss = onDismissHint, onDontShow = onSuppressHint)
        }
        if (!state.isHome) {
            Row {
                if (state.canGoBack) {
                    TextButton(
                        onClick = onGoBack,
                        modifier = Modifier
                            .testTag("backButton")
                            .semantics { contentDescription = "Back" },
                    ) { Text("Back") }
                }
                TextButton(
                    onClick = onHome,
                    modifier = Modifier
                        .testTag("homeButton")
                        .semantics { contentDescription = "Home" }
                        .then(
                            if (state.highlightId == "folderHome") Modifier.border(3.dp, SpeakGreen, RoundedCornerShape(8.dp))
                            else Modifier
                        ),
                ) {
                    Text("Home")
                }
            }
        }
        state.searchGuide?.next?.let { step ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 6.dp)
                    .testTag("searchGuideBanner"),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = "Find ${state.searchGuide?.targetLabel}: ${step.instruction}",
                    modifier = Modifier.weight(1f),
                    color = Ink,
                    fontWeight = FontWeight.SemiBold,
                )
                TextButton(onClick = onCancelGuide, modifier = Modifier.testTag("cancelGuideButton")) {
                    Text("Cancel")
                }
            }
        }
        if (!state.showKeyboard && state.searchGuide == null) {
            RecentsRow(state = state, onTap = onTapRecent, scanHighlightId = state.scanHighlightId)
        }
        if (state.showKeyboard) {
            KeyboardPage(
                state = state,
                onType = onTypeKey,
                onBackspace = onBackspaceKeyboard,
                onClear = onClearKeyboard,
                onSpeak = onSpeakTyped,
                onAddToBar = onAddTypedToBar,
                onAcceptSuggestion = onAcceptSuggestion,
                onClose = onCloseKeyboard,
            )
        } else if (state.loading && state.items.isEmpty() && state.slots.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
        } else {
            BoardGrid(
                state = state,
                onTapItem = onTapItem,
                onLongPressItem = onLongPressItem,
                onViewportWide = onSetViewportWide,
                holdToSelectSeconds = if (state.isEditing) 0.0 else state.holdToSelectSeconds,
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            )
            PageButtonsRow(
                state = state,
                onPrevious = onPreviousPage,
                onNext = onNextPage,
            )
        }
        if (state.isEditing && !state.isHome && !state.usesImportedBoard && state.folderId != null) {
            // Inside a folder on the default board: size this folder only (#163), as iOS folderGridPicker.
            val size = folderGridSize()
            if (size != null) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("folderGridScope"),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("This folder:", fontWeight = FontWeight.SemiBold)
                    TextButton(onClick = { onFolderGridColumns(size.columns - 1) }, modifier = Modifier.testTag("gridColumnsMinus")) { Text("−") }
                    Text("${size.columns} columns", modifier = Modifier.testTag("gridColumns"))
                    TextButton(onClick = { onFolderGridColumns(size.columns + 1) }, modifier = Modifier.testTag("gridColumnsPlus")) { Text("+") }
                    TextButton(onClick = { onFolderGridRows(size.rows - 1) }, modifier = Modifier.testTag("gridRowsMinus")) { Text("−") }
                    Text("${size.rows} rows", modifier = Modifier.testTag("gridRows"))
                    TextButton(onClick = { onFolderGridRows(size.rows + 1) }, modifier = Modifier.testTag("gridRowsPlus")) { Text("+") }
                    if (state.folderGridSize != null) {
                        TextButton(onClick = onFolderGridReset, modifier = Modifier.testTag("folderGridReset")) { Text("Use board size") }
                    }
                }
            }
        }
        if (state.isEditing) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Button(
                    onClick = { adding = "word" },
                    modifier = Modifier.heightIn(min = 52.dp).testTag("addWordButton"),
                ) { Text("Add word") }
                Button(
                    onClick = { adding = "folder" },
                    modifier = Modifier.heightIn(min = 52.dp).testTag("addFolderButton"),
                ) { Text("Add folder") }
                if (!state.selecting) {
                    Button(
                        onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Start) },
                        modifier = Modifier.heightIn(min = 52.dp).testTag("multiSelectStart"),
                    ) { Text("Select") }
                }
            }
            if (state.selecting) MultiEditBar(state, onMultiEdit, onCopyToProfile)
        }
        state.error?.let { message ->
            Text(
                text = message,
                color = ClearRed,
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.testTag("boardError"),
            )
        }
    }
    if (state.awaitingPIN) {
        PinPadOverlay(
            title = "Caregiver PIN",
            message = state.pinMessage,
            onSubmit = onSubmitPIN,
            onCancel = onCancelPIN,
        )
    } else if (state.settingPIN) {
        PinPadOverlay(
            title = "Set a caregiver PIN",
            message = "Choose a 4-digit PIN.",
            confirmTwice = true,
            onSubmit = onSetPIN,
            onCancel = onCancelSetPIN,
        )
    } else if (state.showPhrases) {
        PhrasesSheet(
            state = state,
            barText = remember(state.strip) { messageBarText() },
            pictures = phrasePictures,
            onSay = onSayPhrase,
            onToBar = onPhraseToBar,
            onSave = onSavePhrase,
            onDelete = onDeletePhrase,
            onClose = onClosePhrases,
        )
    } else if (state.showHistory) {
        HistorySheet(
            state = state,
            onReplay = onReplayHistory,
            onClear = if (state.isCaregiver) onClearHistory else null,
            onClose = onCloseHistory,
        )
    } else if (state.showSettings) {
        SettingsSheet(
            state = state,
            onHoldToSelect = onHoldToSelect,
            onIgnoreRepeat = onIgnoreRepeat,
            onAfterWord = onAfterWordDefault,
            onKeepHistory = onKeepHistory,
            onClearHistory = onClearHistory,
            onColorMode = onColorMode,
            onWordTypeColor = onWordTypeColor,
            onVoice = onVoice,
            autoLockMinutes = autoLockMinutes,
            onAutoLockMinutes = onAutoLockMinutes,
            onTryVoice = onTryVoice,
            voiceChoices = voiceChoices,
            onStandardWordTypeColors = onStandardWordTypeColors,
            onBoardBackground = onBoardBackground,
            onMessageBarStyle = onMessageBarStyle,
            onMessageBar = onMessageBar,
            onContentMode = onContentMode,
            onWordAbovePicture = onWordAbovePicture,
            onTextSize = onTextSize,
            onChildCanSearch = onChildCanSearch,
            onImportBoard = onImportBoard,
            onImportBoardFolder = onImportBoardFolder,
            onExportBoard = onExportBoard,
            onImportFolder = onImportFolder,
            onExportFolder = onExportFolder,
            onRemoveImport = onRemoveImport,
            onWordFormKinds = onWordFormKinds,
            onVerbFormLevel = onVerbFormLevel,
            onTypingSpeak = onTypingSpeak,
            onPaging = onPaging,
            onGridColumns = onGridColumns,
            onGridRows = onGridRows,
            onShowMessageVolume = onShowMessageVolume,
            onShowRecents = onShowRecents,
            onStarterBoard = onStarterBoard,
            onShowMoreWords = onShowMoreWords,
            onSwitchScan = onSwitchScan,
            onOpenScanSetup = onOpenScanSetup,
            onOpenHelp = onOpenHelp,
            onStartPinning = onStartPinning,
            onSetSyncToken = onSetSyncToken,
            onClearSyncToken = onClearSyncToken,
            onSyncNow = onSyncNow,
            onSyncsMessageHistory = onSyncsMessageHistory,
            onClose = onCloseSettings,
        )
    } else if (state.showVoiceConfirm) {
        VoiceConfirmSheet(
            state = state,
            onWordChange = onVoiceConfirmWord,
            onAdd = onConfirmVoiceAdd,
            onClose = onCancelVoiceAdd,
        )
    } else if (state.showSearch) {
        SearchSheet(
            state = state,
            onSearch = onSearch,
            onPick = onPickSearchHit,
            onClose = onCloseSearch,
        )
    } else if (state.showForms) {
        WordFormsSheet(state = state, onPick = onPickForm, onClose = onCloseForms)
    } else if (state.showChecklist) {
        ChecklistSheet(
            state = state,
            onToggle = onToggleChecklist,
            onSkip = onSkipChecklist,
            onDismissForGood = onDismissChecklist,
            onOpenHelp = onOpenHelp,
        )
    } else if (state.showHelp) {
        HelpSheet(onClose = onCloseHelp)
    } else if (state.showScanSetup) {
        SwitchScanSetupSheet(
            settings = state.switchScan,
            onHeard = { onScanKey(it) },
            onSave = onSaveScanSetup,
            onClose = onCloseScanSetup,
        )
    } else if (state.showEditor && state.editor != null) {
        ButtonEditorSheet(
            draft = state.editor!!,
            onSave = onSaveEditor,
            onHide = onHideEditor,
            onDelete = onDeleteEditor,
            onMove = onMoveEditor,
            onOpenFolder = onOpenEditorFolder,
            onSaveRecording = onSaveRecording,
            onClearRecording = onClearRecording,
            onPlayRecording = onPlayRecording,
            picturePath = state.imagePaths[state.editor!!.slug],
            onSavePicture = onSavePicture,
            searchPictures = searchPictures,
            onUsePicture = onUsePicture,
            buttonColorHex = state.styles[state.editor!!.slug]?.backgroundHex,
            onButtonColor = onButtonColor,
            onClose = onCloseEditor,
        )
    } else if (adding != null) {
        val links = remember(adding) { if (adding == "folder") folderLinks() else emptyList() }
        AddItemSheet(
            title = if (adding == "folder") "Add a folder" else "Add a word",
            label = if (adding == "folder") "Folder name" else "Word",
            folderLinks = links,
            onAdd = { value, link ->
                if (adding == "folder") onAddFolder(value, link) else onAddWord(value)
                adding = null
            },
            onClose = { adding = null },
        )
    }
    }
    }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MessageBarRow(
    state: BoardUiState,
    onSpeak: () -> Unit,
    onTapBar: () -> Unit,
    onBackspace: () -> Unit,
    onClear: () -> Unit,
    onLongPressChip: (MessageChip) -> Unit,
    onSetPendingVolume: (MessageVolume) -> Unit,
    scanHighlightId: String? = null,
) {
    if (state.messageBarStyle == com.davidgeorgehope.hopesvoice.data.MessageBarStyle.COMPACT_BLUE) {
        CompactMessageBar(state, onTapBar, onBackspace, onLongPressChip)
        return
    }
    // On a phone the three bar buttons leave the sentence almost no room, so
    // narrow screens put the sentence on its own full-width line.
    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
        val narrow = maxWidth < 600.dp
        val strip: @Composable (Modifier) -> Unit = { stripModifier ->
                Row(
                    modifier = stripModifier
                        .heightIn(min = 64.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(Tile)
                        .border(2.dp, Outline, RoundedCornerShape(12.dp))
                        .clickable(onClick = onTapBar)
                        .padding(horizontal = 8.dp, vertical = 6.dp)
                        .horizontalScroll(rememberScrollState())
                        .testTag("messageBar")
                        .semantics {
                            contentDescription = state.spokenSentence.ifBlank { "Message bar" }
                        },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (state.strip.isEmpty) {
                        Text(
                            text = "Tap a word to build a sentence",
                            color = Ink.copy(alpha = 0.45f),
                            fontSize = 16.sp,
                        )
                    } else {
                        state.strip.chips.forEach { chip ->
                            Column(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(Paper)
                                    .border(2.dp, Outline, RoundedCornerShape(8.dp))
                                    .combinedClickable(onClick = {}, onLongClick = { onLongPressChip(chip) })
                                    .padding(horizontal = 8.dp, vertical = 4.dp)
                                    .testTag("chip-${chip.id}"),
                                horizontalAlignment = Alignment.CenterHorizontally,
                            ) {
                                val chipPath = state.imagePaths[chip.card.slug]
                                if (chipPath != null) {
                                    CachedPecsImage(
                                        path = chipPath,
                                        label = chip.spokenText,
                                        modifier = Modifier.height(28.dp).width(28.dp),
                                    )
                                }
                                Text(
                                    text = chip.spokenText,
                                    fontSize = 16.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = Ink,
                                )
                            }
                        }
                    }
                }
        }
        val volume: @Composable () -> Unit = {
                if (state.showMessageVolume) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        MessageVolume.entries.forEach { level ->
                            val active = state.pendingVolume == level
                            Button(
                                onClick = { onSetPendingVolume(level) },
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = if (active) SpeakGreen else Tile,
                                    contentColor = if (active) androidx.compose.ui.graphics.Color.White else Ink,
                                ),
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .testTag("volume-${level.encode()}"),
                            ) { Text(level.title, fontWeight = FontWeight.Bold, fontSize = 13.sp) }
                        }
                    }
                }
        }
        val buttons: @Composable (Modifier) -> Unit = { buttonModifier ->
            BarButton(label = "Speak", color = SpeakGreen, tag = "speakButton", onClick = onSpeak, highlighted = scanHighlightId == "speakSentence", modifier = buttonModifier)
            BarButton(label = "Backspace", color = Outline, tag = "backspaceButton", onClick = onBackspace, highlighted = scanHighlightId == "backspaceSentence", modifier = buttonModifier)
            BarButton(label = "Clear", color = ClearRed, tag = "clearButton", onClick = onClear, highlighted = scanHighlightId == "clearSentence", modifier = buttonModifier)
        }
        if (narrow) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                strip(Modifier.fillMaxWidth())
                volume()
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    buttons(Modifier.weight(1f))
                }
            }
        } else {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                strip(Modifier.weight(1f))
                volume()
                buttons(Modifier)
            }
        }
    }
}

@Composable
private fun BarButton(label: String, color: androidx.compose.ui.graphics.Color, tag: String, onClick: () -> Unit, highlighted: Boolean = false, modifier: Modifier = Modifier) {
    Button(
        onClick = onClick,
        colors = ButtonDefaults.buttonColors(containerColor = color, contentColor = androidx.compose.ui.graphics.Color.White),
        modifier = modifier
            .heightIn(min = 56.dp)
            .widthIn(min = 88.dp)
            .testTag(if (highlighted) "scanHighlight" else tag)
            .then(scanHighlightModifier(highlighted))
            .semantics { contentDescription = label },
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 12.dp, vertical = 8.dp),
    ) {
        Text(label, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, softWrap = false)
    }
}

@Composable
private fun BoardGrid(
    state: BoardUiState,
    onTapItem: (BoardItem) -> Unit,
    onLongPressItem: (BoardItem) -> Unit = {},
    onViewportWide: (Boolean) -> Unit = {},
    modifier: Modifier = Modifier,
    holdToSelectSeconds: Double = 0.0,
) {
    BoxWithConstraints(modifier = modifier) {
        val wide = maxWidth >= 600.dp
        LaunchedEffect(wide) { onViewportWide(wide) }
        val columns = when {
            state.usesImportedBoard || state.slots.isNotEmpty() -> maxOf(1, state.gridCols)
            state.isHome -> CoreWords.COLUMNS_PER_ROW
            else -> state.folderGridSize?.columns ?: GridSize.resolveColumns(state.gridColumnsSetting, wide)
        }
        val allSlots = if (state.slots.isNotEmpty()) {
            state.slots
        } else {
            state.items.mapIndexed { index, item ->
                com.davidgeorgehope.hopesvoice.data.BoardSlot(
                    row = index / columns,
                    col = index % columns,
                    item = item,
                    style = state.styles[item.slug] ?: com.davidgeorgehope.hopesvoice.data.CellStyle.DEFAULT,
                )
            }
        }
        // Kid and caregiver viewing: empty rows at the top slide away so the buttons start at the
        // top (#213). Edit keeps every saved seat so moves save real positions.
        val displaySlots = if (state.usesImportedBoard && !state.isEditing) {
            com.davidgeorgehope.hopesvoice.data.dropEmptyTopRows(allSlots)
        } else {
            allSlots
        }
        val rowsPerPage = state.folderGridSize?.rows ?: GridSize.resolveRows(state.gridRowsSetting, wide)
        val slots = if (state.paging.showButtons) {
            if (state.slots.isNotEmpty()) BoardPaging.sliceSlots(displaySlots, rowsPerPage, state.page)
            else {
                val packed = BoardPaging.slicePacked(state.items, columns, rowsPerPage, state.page)
                packed.mapIndexed { index, item ->
                    com.davidgeorgehope.hopesvoice.data.BoardSlot(
                        row = index / columns,
                        col = index % columns,
                        item = item,
                        style = state.styles[item.slug] ?: com.davidgeorgehope.hopesvoice.data.CellStyle.DEFAULT,
                    )
                }
            }
        } else {
            displaySlots
        }
        // Core-word home on a wide, short screen (landscape tablet): square tiles sized so all six core rows fit on the
        // first screen, as on iPad (#162). Elsewhere tiles stay as wide as their column.
        val coreRows = (CoreWords.WORDS.size + columns - 1) / columns
        val cellWidth = (maxWidth - 8.dp * (columns - 1)) / columns
        val fitHeight = (maxHeight - 8.dp * (coreRows - 1)) / coreRows
        val fitCore = if (state.isHome && state.slots.isEmpty() && !state.paging.showButtons && fitHeight < cellWidth) {
            maxOf(fitHeight, 88.dp)
        } else null
        // Phone: the cell is as wide as its column and as tall as iOS's compact rules make it (#181).
        val isImportedLandscape = (state.usesImportedBoard || state.slots.isNotEmpty()) && maxWidth > maxHeight
        val phoneCell = if (!wide) TileLayout.cellWidth(maxWidth.value + TileLayout.GRID_PADDING * 2, columns) else null
        val occupied = slots.filter { it.item != null }.map { it.row }.distinct().size
        val totalSlotRows = (slots.maxOfOrNull { it.row } ?: 0) + 1
        val targetRows = if (totalSlotRows > rowsPerPage) rowsPerPage else if (state.isEditing) maxOf(rowsPerPage, occupied) else maxOf(occupied, 1)
        val fixedTileHeight = when {
            isImportedLandscape -> {
                val vp = if (phoneCell != null) TileLayout.GRID_PADDING + TileLayout.HIGHLIGHT_STROKE else 0.0
                val cw = phoneCell ?: cellWidth.value.toDouble()
                TileLayout.landscapeImportedCellHeight(
                    available = maxHeight.value.toDouble(),
                    rows = targetRows,
                    cellWidth = cw,
                    verticalPadding = vp,
                    spacing = 8.0,
                    compact = !wide,
                ).dp
            }
            phoneCell != null -> {
                val rowsForSize = if (state.isEditing) maxOf(rowsPerPage, occupied) else maxOf(occupied, 1)
                TileLayout.cellHeight(maxHeight.value.toDouble(), rowsForSize, phoneCell).dp
            }
            else -> null
        }
        val density = androidx.compose.ui.platform.LocalDensity.current.density
        val imageEdge = BoundedCache.tileEdge(phoneCell ?: (cellWidth.value.toDouble()), density.toDouble())
        LazyVerticalGrid(
            columns = GridCells.Fixed(columns),
            modifier = Modifier.fillMaxSize().testTag("boardGrid"),
            contentPadding = if (phoneCell != null) PaddingValues(vertical = (TileLayout.GRID_PADDING + TileLayout.HIGHLIGHT_STROKE).dp) else PaddingValues(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            itemsIndexed(
                items = slots,
                key = { index, slot -> slot.item?.slug ?: "empty-${slot.row}-${slot.col}-$index" },
            ) { _, slot ->
                val item = slot.item
                if (item == null) {
                    Spacer(fitCore?.let { Modifier.fillMaxWidth().height(it) } ?: fixedTileHeight?.let { Modifier.fillMaxWidth().height(it) } ?: Modifier.aspectRatio(1f))
                } else {
                    key(item.slug) {
                        val sized = fitCore?.let { Modifier.fillMaxWidth().height(it).wrapContentWidth().width(it) }
                            ?: fixedTileHeight?.let { Modifier.fillMaxWidth().height(it) } ?: Modifier
                        PecsBoardTile(
                            modifier = if (state.isEditing) sized.multiEditMarks(item.slug in state.selected, item.slug in state.hiddenIds) else sized,
                            item = item,
                            imagePath = state.imagePaths[item.slug],
                            onClick = { onTapItem(item) },
                            onLongClick = if (holdToSelectSeconds <= 0.0) {{ onLongPressItem(item) }} else null,
                            holdToSelectSeconds = holdToSelectSeconds,
                            style = state.styles[item.slug] ?: slot.style,
                            display = state.display,
                            highlighted = state.highlightId == item.slug ||
                                state.highlightId == "folder:${item.slug}" ||
                                (item is BoardItem.Folder && (
                                    state.highlightId == "folder:${item.folder.targetId ?: item.slug}" ||
                                    (state.highlightId == "folderHome" && item.slug == "folderHome")
                                )),
                            scanHighlighted = state.scanHighlightId == "card-${item.slug}" ||
                                state.scanHighlightId == "folder-${item.slug}" ||
                                state.scanHighlightId == "coreWord-${item.slug}",
                            comingSoon = item.slug in state.comingSoon || "folder:${item.slug}" in state.comingSoon,
                            phoneCellWidth = phoneCell,
                            hasFixedHeight = fixedTileHeight != null,
                            imageEdge = imageEdge,
                        )
                    }
                }
            }
        }
    }
}

private val SelectBlue = androidx.compose.ui.graphics.Color(0xFF1A5FB4)

/** Edit only: chosen buttons get a thick blue ring, hidden ones are dimmed (#168). */
private fun Modifier.multiEditMarks(selected: Boolean, hidden: Boolean): Modifier {
    var m = this
    if (hidden) m = m.alpha(0.45f)
    if (selected) {
        m = m.border(6.dp, SelectBlue, androidx.compose.foundation.shape.RoundedCornerShape(14.dp))
            .semantics { stateDescription = "Selected" }
    }
    return m
}

@Composable
private fun MultiEditBar(
    state: com.davidgeorgehope.hopesvoice.board.BoardUiState,
    onMultiEdit: (com.davidgeorgehope.hopesvoice.board.MultiEditAction) -> Unit,
    onCopyToProfile: (String) -> Unit = {},
) {
    var coloring by remember { mutableStateOf(false) }
    var moving by remember { mutableStateOf(false) }
    var copyingTo by remember { mutableStateOf(false) }
    if (copyingTo) {
        AlertDialog(
            onDismissRequest = { copyingTo = false },
            title = { Text("Copy to") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()).testTag("multiCopyToList")) {
                    state.profiles.filter { !it.active }.forEach { profile ->
                        TextButton(
                            onClick = { copyingTo = false; onCopyToProfile(profile.id) },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("multiCopyTo-" + profile.id),
                        ) { Text(profile.name) }
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { copyingTo = false }) { Text("Cancel") } },
        )
    }
    val chosen = state.selected.isNotEmpty()
    if (moving) {
        AlertDialog(
            onDismissRequest = { moving = false },
            title = { Text("Move to") },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState()).testTag("multiMoveList")) {
                    TextButton(
                        onClick = { moving = false; onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Move(null)) },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("multiMoveHome"),
                    ) { Text("Home") }
                    state.moveFolders.forEach { (id, name) ->
                        TextButton(
                            onClick = { moving = false; onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Move(id)) },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("multiMove-$id"),
                        ) { Text(name) }
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { moving = false }, modifier = Modifier.testTag("multiMoveCancel")) { Text("Cancel") } },
            modifier = Modifier.testTag("multiMoveDialog"),
        )
    }
    Column(modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("multiEditBar")) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.horizontalScroll(rememberScrollState()),
        ) {
            Text("${state.selected.size} selected", fontWeight = FontWeight.SemiBold, modifier = Modifier.testTag("multiSelectedCount"))
            TextButton(onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.SelectAll) }, modifier = Modifier.testTag("multiSelectAll")) { Text("Select all") }
            Button(onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Hide) }, enabled = chosen, modifier = Modifier.heightIn(min = 52.dp).testTag("multiHide")) { Text("Hide") }
            Button(onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Show) }, enabled = chosen, modifier = Modifier.heightIn(min = 52.dp).testTag("multiShow")) { Text("Show") }
            Button(onClick = { coloring = !coloring }, enabled = chosen, modifier = Modifier.heightIn(min = 52.dp).testTag("multiColor")) { Text("Color") }
            if (!state.usesImportedBoard) {
                Button(onClick = { moving = true }, enabled = chosen, modifier = Modifier.heightIn(min = 52.dp).testTag("multiMove")) { Text("Move") }
                Button(onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Copy) }, enabled = chosen, modifier = Modifier.heightIn(min = 52.dp).testTag("multiCopy")) { Text("Copy") }
                Button(onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Paste) }, enabled = state.canPasteMultiEdit, modifier = Modifier.heightIn(min = 52.dp).testTag("multiPaste")) { Text("Paste") }
                val others = state.profiles.filter { !it.active }
                if (others.isNotEmpty()) {
                    Button(onClick = { copyingTo = true }, enabled = chosen, modifier = Modifier.heightIn(min = 52.dp).testTag("multiCopyTo")) { Text("Copy to") }
                }
            }
            TextButton(onClick = { onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Undo) }, enabled = state.canUndoMultiEdit, modifier = Modifier.testTag("multiUndo")) { Text("Undo") }
            TextButton(onClick = { coloring = false; onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Done) }, modifier = Modifier.testTag("multiSelectDone")) { Text("Done") }
        }
        if (coloring && chosen) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
            ) {
                com.davidgeorgehope.hopesvoice.data.WordTypeColors.PALETTE.forEach { hex ->
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(androidx.compose.foundation.shape.RoundedCornerShape(10.dp))
                            .background(androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor("#$hex")))
                            .border(1.dp, Ink, androidx.compose.foundation.shape.RoundedCornerShape(10.dp))
                            .clickable { coloring = false; onMultiEdit(com.davidgeorgehope.hopesvoice.board.MultiEditAction.Color(hex)) }
                            .semantics { contentDescription = "Color $hex" }
                            .testTag("multiColor-$hex"),
                    )
                }
            }
        }
    }
}

/** The thin solid blue message bar (#169), as iOS compactMessageBar: tap the bar to speak, X deletes the last word. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CompactMessageBar(
    state: BoardUiState,
    onTapBar: () -> Unit,
    onBackspace: () -> Unit,
    onLongPressChip: (MessageChip) -> Unit,
) {
    val bar = androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor("#${com.davidgeorgehope.hopesvoice.data.MessageBarStyle.COMPACT_BAR_HEX}"))
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp).height(57.dp).background(bar),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .clickable(onClick = onTapBar)
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 8.dp)
                .testTag("messageBar")
                .semantics { contentDescription = state.spokenSentence.ifBlank { "Message bar" } },
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            state.strip.chips.forEach { chip ->
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier
                        .combinedClickable(onClick = onTapBar, onLongClick = { onLongPressChip(chip) })
                        .padding(bottom = 4.dp)
                        .testTag("chip-${chip.id}"),
                ) {
                    Text(
                        chip.spokenText,
                        color = androidx.compose.ui.graphics.Color(0xFFD1D1D1),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        fontStyle = androidx.compose.ui.text.font.FontStyle.Italic,
                        maxLines = 1,
                    )
                    val chipPath = state.imagePaths[chip.card.slug]
                    if (chipPath != null) {
                        CachedPecsImage(path = chipPath, label = chip.spokenText, modifier = Modifier.width(36.dp).height(28.dp))
                    } else {
                        Box(Modifier.width(36.dp).height(28.dp).background(androidx.compose.ui.graphics.Color.White.copy(alpha = 0.15f)))
                    }
                }
            }
        }
        Box(
            modifier = Modifier
                .padding(end = 8.dp)
                .size(48.dp)
                .clickable(enabled = !state.strip.isEmpty, onClick = onBackspace)
                .semantics { contentDescription = "Delete last" }
                .testTag("backspaceButton"),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                Modifier.size(30.dp).clip(androidx.compose.foundation.shape.CircleShape).background(androidx.compose.ui.graphics.Color.Black),
                contentAlignment = Alignment.Center,
            ) { Text("✕", color = androidx.compose.ui.graphics.Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold) }
        }
    }
}
