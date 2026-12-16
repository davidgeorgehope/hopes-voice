package com.davidgeorgehope.hopesvoice.ui

import com.davidgeorgehope.hopesvoice.speech.ButtonVoiceRecorder
import com.davidgeorgehope.hopesvoice.data.WordForms
import com.davidgeorgehope.hopesvoice.data.TypingSpeakSettings
import com.davidgeorgehope.hopesvoice.data.GridSize
import com.davidgeorgehope.hopesvoice.data.BoardPaging
import androidx.core.content.ContextCompat
import androidx.compose.ui.platform.LocalContext
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import android.content.pm.PackageManager
import android.Manifest
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import com.davidgeorgehope.hopesvoice.board.EditorDraft
import com.davidgeorgehope.hopesvoice.data.AfterWord
import com.davidgeorgehope.hopesvoice.data.CaregiverHelp
import com.davidgeorgehope.hopesvoice.data.SwitchScanSpeed
import com.davidgeorgehope.hopesvoice.data.SwitchScanSettings
import com.davidgeorgehope.hopesvoice.data.SwitchScanPattern
import com.davidgeorgehope.hopesvoice.data.SwitchScanMode
import com.davidgeorgehope.hopesvoice.data.KioskGuidance
import com.davidgeorgehope.hopesvoice.data.ButtonContentMode
import com.davidgeorgehope.hopesvoice.data.ButtonTextSize
import com.davidgeorgehope.hopesvoice.data.ColorMode
import com.davidgeorgehope.hopesvoice.data.SearchHit
import com.davidgeorgehope.hopesvoice.data.MessageHistory
import com.davidgeorgehope.hopesvoice.data.MessageHistoryItem
import com.davidgeorgehope.hopesvoice.data.TouchSettings
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

@Composable
fun HistorySheet(
    state: BoardUiState,
    onReplay: (MessageHistoryItem) -> Unit,
    onClear: (() -> Unit)?,
    onClose: () -> Unit,
) {
    val groups = remember(state.history) {
        MessageHistory.grouped(state.history, nowMs = System.currentTimeMillis())
    }
    OverlaySheet(tag = "historySheet", onClose = onClose) {
        Text("Spoken messages", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        if (groups.isEmpty()) {
            Text(
                "No spoken messages yet. Speak a sentence from the message bar to save it here.",
                color = sheetInk.copy(alpha = 0.7f),
                modifier = Modifier.padding(top = 12.dp, bottom = 12.dp),
            )
        } else {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 420.dp)
                    .verticalScroll(rememberScrollState())
                    .padding(top = 8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                groups.forEach { section ->
                    Text(section.group.title, fontWeight = FontWeight.SemiBold, color = sheetInk, fontSize = 16.sp)
                    section.items.forEach { item ->
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(Tile)
                                .border(2.dp, sheetOutline, RoundedCornerShape(12.dp))
                                .clickable { onReplay(item) }
                                .padding(12.dp)
                                .testTag("history-${item.id}")
                                .semantics { contentDescription = "Replay ${item.displayText}" },
                        ) {
                            Text(item.displayText, fontWeight = FontWeight.Bold, color = Ink, fontSize = 18.sp)
                        }
                    }
                }
            }
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (onClear != null && state.history.isNotEmpty()) {
                TextButton(onClick = onClear, modifier = Modifier.testTag("clearHistoryButton")) {
                    Text("Clear history", color = sheetDanger, fontWeight = FontWeight.SemiBold)
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeHistoryButton")) {
                Text("Done", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
        }
    }
}

@Composable
fun SettingsSheet(
    state: BoardUiState,
    onHoldToSelect: (Double) -> Unit,
    onIgnoreRepeat: (Double) -> Unit,
    onAfterWord: (AfterWord) -> Unit,
    onKeepHistory: (Boolean) -> Unit,
    onClearHistory: () -> Unit,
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
    onWordFormKinds: (WordForms.Kinds) -> Unit = {},
    onVerbFormLevel: (WordForms.VerbLevel) -> Unit = {},
    onTypingSpeak: (TypingSpeakSettings) -> Unit = {},
    onPaging: (BoardPaging) -> Unit = {},
    onGridColumns: (Int) -> Unit = {},
    onGridRows: (Int) -> Unit = {},
    onShowMessageVolume: (Boolean) -> Unit = {},
    onShowRecents: (Boolean) -> Unit = {},
    onStarterBoard: (com.davidgeorgehope.hopesvoice.data.StarterBoard, com.davidgeorgehope.hopesvoice.data.NotReadyStyle) -> Unit = { _, _ -> },
    onShowMoreWords: () -> Unit = {},
    onSwitchScan: (SwitchScanSettings) -> Unit = {},
    onOpenScanSetup: () -> Unit = {},
    onOpenHelp: () -> Unit = {},
    onStartPinning: () -> Unit = {},
    onSetSyncToken: (String) -> Unit = {},
    onClearSyncToken: () -> Unit = {},
    onSyncNow: () -> Unit = {},
    onSyncsMessageHistory: (Boolean) -> Unit = {},
    onClose: () -> Unit,
) {
    OverlaySheet(tag = "settingsSheet", onClose = onClose) {
        Text("Touch and history", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        Text(
            "These settings are for this profile on this device.",
            color = sheetInk.copy(alpha = 0.7f),
            modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
        )
        // Everything but Done scrolls, and the list takes only the room the screen has, so Done stays on a phone.
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            ChoiceRow(
                title = "Hold to select",
                help = "A button is chosen only after the finger stays on it this long.",
                choices = TouchSettings.HOLD_TO_SELECT_CHOICES,
                selected = state.holdToSelectSeconds,
                tag = "holdToSelect",
                onPick = onHoldToSelect,
            )
            ChoiceRow(
                title = "Ignore repeated taps",
                help = "After a button is chosen, more taps are ignored for this long.",
                choices = TouchSettings.IGNORE_REPEAT_CHOICES,
                selected = state.ignoreRepeatSeconds,
                tag = "ignoreRepeat",
                onPick = onIgnoreRepeat,
            )
            Text("After a word", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "Where to go after a word is chosen. A button can override this.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                AfterChoice("Stay here", AfterWord.STAY, state.afterWordDefault, onAfterWord)
                AfterChoice("Back one folder", AfterWord.BACK, state.afterWordDefault, onAfterWord)
                AfterChoice("Return Home", AfterWord.HOME, state.afterWordDefault, onAfterWord)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Keep spoken message history", modifier = Modifier.weight(1f), color = sheetInk, fontWeight = FontWeight.SemiBold)
                TextButton(
                    onClick = { onKeepHistory(!state.keepMessageHistory) },
                    modifier = Modifier.testTag("keepHistoryToggle"),
                ) {
                    Text(if (state.keepMessageHistory) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk)
                }
            }
            if (state.keepMessageHistory && state.history.isNotEmpty()) {
                TextButton(onClick = onClearHistory, modifier = Modifier.testTag("settingsClearHistory")) {
                    Text("Clear history", color = sheetDanger, fontWeight = FontWeight.SemiBold)
                }
            }
            Text("Return to kid mode", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState()).testTag("settingsAutoLock")) {
                val current = autoLockMinutes()
                for (m in com.davidgeorgehope.hopesvoice.caregiver.CaregiverMode.AUTO_LOCK_MINUTE_CHOICES) {
                    val label = when (m) { 0 -> "Off"; 1 -> "After 1 minute"; else -> "After $m minutes" }
                    ModeChip(label, current == m, "autoLock-$m") { onAutoLockMinutes(m) }
                }
            }
            Text("After this long with no touches, the board goes back to kid mode.", color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
            VoiceRows(state.voice, voiceChoices, onVoice, onTryVoice)
            Text("Button colors", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "Part-of-speech colors on the rim (PECS look) or as a fill. Turn off to use a plain ink rim.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Rim color", state.colors.mode == ColorMode.BORDER && state.colors.usesFitzgerald, "colorMode-border") {
                    onColorMode(ColorMode.BORDER)
                }
                ModeChip("Fill color", state.colors.mode == ColorMode.FILL && state.colors.usesFitzgerald, "colorMode-fill") {
                    onColorMode(ColorMode.FILL)
                }
                ModeChip("Off", !state.colors.usesFitzgerald || state.colors.mode == ColorMode.CUSTOM, "colorMode-off") {
                    onColorMode(ColorMode.CUSTOM)
                }
            }
            if (state.colors.usesFitzgerald && state.colors.mode != ColorMode.CUSTOM) {
                WordTypeColorRows(state.colors.colors, onWordTypeColor, onStandardWordTypeColors)
            }
            BoardLookRows(state.boardBackgroundHex, state.messageBarStyle, onBoardBackground, onMessageBarStyle)
            MessageBarSwitchRows(state.messageBar, onMessageBar)
            Text("Button look", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Picture and word", state.display.content == ButtonContentMode.PICTURE_AND_WORD, "content-both") {
                    onContentMode(ButtonContentMode.PICTURE_AND_WORD)
                }
                ModeChip("Picture only", state.display.content == ButtonContentMode.PICTURE_ONLY, "content-picture") {
                    onContentMode(ButtonContentMode.PICTURE_ONLY)
                }
                ModeChip("Word only", state.display.content == ButtonContentMode.WORD_ONLY, "content-word") {
                    onContentMode(ButtonContentMode.WORD_ONLY)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Word under picture", !state.display.wordAbovePicture, "label-below") {
                    onWordAbovePicture(false)
                }
                ModeChip("Word above picture", state.display.wordAbovePicture, "label-above") {
                    onWordAbovePicture(true)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Small text", state.display.textSize == ButtonTextSize.SMALL, "text-small") {
                    onTextSize(ButtonTextSize.SMALL)
                }
                ModeChip("Medium text", state.display.textSize == ButtonTextSize.MEDIUM, "text-medium") {
                    onTextSize(ButtonTextSize.MEDIUM)
                }
                ModeChip("Large text", state.display.textSize == ButtonTextSize.LARGE, "text-large") {
                    onTextSize(ButtonTextSize.LARGE)
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Child can search the board", modifier = Modifier.weight(1f), color = sheetInk, fontWeight = FontWeight.SemiBold)
                TextButton(
                    onClick = { onChildCanSearch(!state.childCanSearch) },
                    modifier = Modifier.testTag("childCanSearchToggle"),
                ) {
                    Text(if (state.childCanSearch) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk)
                }
            }
            Text("Word forms", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "Long-press a word to pick a form such as goes, going, went, or gone. Turn a kind off to leave those words as they are.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            val kinds = state.wordFormKinds
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Nouns", kinds.nouns, "forms-nouns") { onWordFormKinds(kinds.copy(nouns = !kinds.nouns)) }
                ModeChip("Verbs", kinds.verbs, "forms-verbs") { onWordFormKinds(kinds.copy(verbs = !kinds.verbs)) }
                ModeChip("Pronouns", kinds.pronouns, "forms-pronouns") { onWordFormKinds(kinds.copy(pronouns = !kinds.pronouns)) }
                ModeChip("Adjectives", kinds.adjectives, "forms-adjectives") { onWordFormKinds(kinds.copy(adjectives = !kinds.adjectives)) }
            }
            Text("Verb forms", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                WordForms.VerbLevel.entries.forEach { level ->
                    ModeChip(level.title, state.verbFormLevel == level, "verbLevel-${level.encode()}") {
                        onVerbFormLevel(level)
                    }
                }
            }
            Text("Typing keyboard", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "Speak as you type letters, finished words, or a finished sentence. Punctuation can be spoken by name.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            val typing = state.typingSpeak
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Letters", typing.letters, "typing-letters") { onTypingSpeak(typing.copy(letters = !typing.letters)) }
                ModeChip("Words", typing.words, "typing-words") { onTypingSpeak(typing.copy(words = !typing.words)) }
                ModeChip("Sentences", typing.sentences, "typing-sentences") { onTypingSpeak(typing.copy(sentences = !typing.sentences)) }
                ModeChip("Punctuation", typing.punctuation, "typing-punctuation") { onTypingSpeak(typing.copy(punctuation = !typing.punctuation)) }
                ModeChip("Big keys", typing.bigKeys, "typing-bigKeys") { onTypingSpeak(typing.copy(bigKeys = !typing.bigKeys)) }
            }
            Text("Grid size", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "Columns and rows for folders on this profile. Home core words stay six across. Auto uses three by four on a phone and four by six on a tablet.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Text("Columns", color = sheetInk, fontSize = 14.sp)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Auto", state.gridColumnsSetting == 0, "gridCols-auto") { onGridColumns(0) }
                (GridSize.COLUMN_RANGE).forEach { n ->
                    ModeChip("$n", state.gridColumnsSetting == n, "gridCols-$n") { onGridColumns(n) }
                }
            }
            Text("Rows", color = sheetInk, fontSize = 14.sp)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                ModeChip("Auto", state.gridRowsSetting == 0, "gridRows-auto") { onGridRows(0) }
                (GridSize.ROW_RANGE).forEach { n ->
                    ModeChip("$n", state.gridRowsSetting == n, "gridRows-$n") { onGridRows(n) }
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Page buttons (Next / Previous)", modifier = Modifier.weight(1f), color = sheetInk, fontWeight = FontWeight.SemiBold)
                TextButton(
                    onClick = { onPaging(state.paging.copy(showButtons = !state.paging.showButtons)) },
                    modifier = Modifier.testTag("pageButtonsToggle"),
                ) {
                    Text(if (state.paging.showButtons) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk)
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Soft / Normal / Loud on the message bar", modifier = Modifier.weight(1f), color = sheetInk, fontWeight = FontWeight.SemiBold)
                TextButton(
                    onClick = { onShowMessageVolume(!state.showMessageVolume) },
                    modifier = Modifier.testTag("messageVolumeToggle"),
                ) {
                    Text(if (state.showMessageVolume) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk)
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Show recents", modifier = Modifier.weight(1f), color = sheetInk, fontWeight = FontWeight.SemiBold)
                TextButton(
                    onClick = { onShowRecents(!state.showRecents) },
                    modifier = Modifier.testTag("showRecentsToggle"),
                ) {
                    Text(if (state.showRecents) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk)
                }
            }
            if (!state.usesImportedBoard) {
                StarterRows(state, onStarterBoard, onShowMoreWords)
            }
            Text("Switches", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "A highlight moves across the board. A switch or the Space bar chooses the highlighted button. A second switch, or Enter, can move the highlight.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                SwitchScanMode.entries.forEach { mode ->
                    ModeChip(mode.title, state.switchScan.mode == mode, "scanMode-${mode.encode()}") {
                        onSwitchScan(state.switchScan.copy(mode = mode))
                    }
                }
            }
            if (state.switchScan.mode != SwitchScanMode.OFF) {
                Text("Speed", color = sheetInk, fontSize = 14.sp)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                    SwitchScanSpeed.entries.forEach { speed ->
                        ModeChip(speed.title, state.switchScan.speed == speed, "scanSpeed-${speed.encode()}") {
                            onSwitchScan(state.switchScan.copy(speed = speed))
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                    SwitchScanPattern.entries.forEach { pattern ->
                        ModeChip(pattern.title, state.switchScan.pattern == pattern, "scanPattern-${pattern.encode()}") {
                            onSwitchScan(state.switchScan.copy(pattern = pattern))
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Pause on the first item", modifier = Modifier.weight(1f), color = sheetInk)
                    TextButton(
                        onClick = { onSwitchScan(state.switchScan.copy(pauseOnFirst = !state.switchScan.pauseOnFirst)) },
                        modifier = Modifier.testTag("scanPauseToggle"),
                    ) { Text(if (state.switchScan.pauseOnFirst) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk) }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Speak the name of the highlighted button", modifier = Modifier.weight(1f), color = sheetInk)
                    TextButton(
                        onClick = { onSwitchScan(state.switchScan.copy(speakName = !state.switchScan.speakName)) },
                        modifier = Modifier.testTag("scanSpeakNameToggle"),
                    ) { Text(if (state.switchScan.speakName) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk) }
                }
                Button(onClick = onOpenScanSetup, modifier = Modifier.heightIn(min = 48.dp).testTag("openScanSetupButton")) {
                    Text("Set up switches")
                }
            }
            Text(KioskGuidance.TITLE, fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(KioskGuidance.INTRO, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
            KioskGuidance.STEPS.forEachIndexed { index, step ->
                Text("${index + 1}. $step", color = sheetInk, fontSize = 14.sp)
            }
            Button(onClick = onStartPinning, modifier = Modifier.heightIn(min = 48.dp).testTag("startPinningButton")) {
                Text(KioskGuidance.START_LABEL)
            }
            Text(KioskGuidance.START_HELP, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
            Text(KioskGuidance.TALKBACK_TITLE, fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(KioskGuidance.TALKBACK_INTRO, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
            Button(onClick = onOpenHelp, modifier = Modifier.heightIn(min = 48.dp).testTag("settingsOpenHelp")) {
                Text("Open Help")
            }
            Text("Move a board or folder", fontWeight = FontWeight.SemiBold, color = sheetInk)
            Text(
                "Share a board or a single folder as a JSON file families can open on an iPad or another Android tablet. Pictures already saved on this device go with a folder share. Importing a full board is only for this profile and can be removed. Pick a board folder to bring its pictures too.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                Button(onClick = onImportBoard, modifier = Modifier.testTag("importBoardButton")) { Text("Import board") }
                Button(onClick = onImportBoardFolder, modifier = Modifier.testTag("importBoardFolderButton")) { Text("Import board folder") }
                Button(onClick = onExportBoard, modifier = Modifier.testTag("exportBoardButton")) { Text("Export board") }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                Button(onClick = onImportFolder, modifier = Modifier.testTag("importFolderButton")) { Text("Import folder") }
                Button(onClick = onExportFolder, modifier = Modifier.testTag("exportFolderButton")) { Text("Share this folder") }
            }
            if (state.usesImportedBoard) {
                TextButton(onClick = onRemoveImport, modifier = Modifier.testTag("removeImportButton")) {
                    Text("Remove imported board", color = sheetDanger, fontWeight = FontWeight.SemiBold)
                }
            }
            state.importError?.let { message ->
                Text(message, color = sheetDanger, modifier = Modifier.testTag("importError"))
            }
            SyncSettingsSection(
                state = state,
                onSetToken = onSetSyncToken,
                onClearToken = onClearSyncToken,
                onSyncNow = onSyncNow,
                onSyncsHistory = onSyncsMessageHistory,
            )
        }
        Row(modifier = Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeSettingsButton")) {
                Text("Done", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
        }
    }
}

/**
 * Settings › Start with (#172), as iOS Board settings: how full Home starts, how words not ready yet look, and
 * "Show a few more words". Choosing a preset applies it to Home right away.
 */
@Composable
private fun StarterRows(
    state: BoardUiState,
    onStarterBoard: (com.davidgeorgehope.hopesvoice.data.StarterBoard, com.davidgeorgehope.hopesvoice.data.NotReadyStyle) -> Unit,
    onShowMoreWords: () -> Unit,
) {
    val board = state.starterBoard ?: com.davidgeorgehope.hopesvoice.data.StarterBoard.CORE_AND_FOLDERS
    val style = state.notReadyStyle
    Text("Start with", fontWeight = FontWeight.SemiBold, color = sheetInk)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState()).testTag("settingsStarterBoard")) {
        for (b in com.davidgeorgehope.hopesvoice.data.StarterBoard.entries) {
            ModeChip(b.title, board == b, "starterBoard-${b.raw}") { onStarterBoard(b, style) }
        }
    }
    Text(board.detail, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
    Text("Words not ready yet", fontWeight = FontWeight.SemiBold, color = sheetInk)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState()).testTag("settingsNotReadyStyle")) {
        for (st in com.davidgeorgehope.hopesvoice.data.NotReadyStyle.entries) {
            ModeChip(st.title, style == st, "notReady-${st.raw}") { onStarterBoard(board, st) }
        }
    }
    Text(
        "Empty spots leave a gap. Coming soon keeps the button, dimmed, so the child can see it is on the way.",
        color = sheetInk.copy(alpha = 0.7f),
        fontSize = 14.sp,
    )
    if (state.canShowMoreWords) {
        TextButton(onClick = onShowMoreWords, modifier = Modifier.testTag("settingsShowMoreWords")) {
            Text("Show a few more words", color = sheetInk, fontWeight = FontWeight.SemiBold)
        }
    }
}

/** Settings › Voice (#165): device voice, rate and pitch (iOS ranges and steps), and Try it. */
@Composable
private fun VoiceRows(
    voice: com.davidgeorgehope.hopesvoice.data.VoiceSettings,
    choices: () -> List<com.davidgeorgehope.hopesvoice.data.VoiceOption>,
    onVoice: (com.davidgeorgehope.hopesvoice.data.VoiceSettings) -> Unit,
    onTry: () -> Unit,
) {
    Text("Voice", fontWeight = FontWeight.SemiBold, color = sheetInk)
    Text("Buttons speak with", color = sheetInk)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState()).testTag("settingsButtonVoice")) {
        ModeChip("Recorded voice (Eve)", !voice.buttonsUseDeviceVoice, "buttonVoice-recorded") { onVoice(voice.copy(buttonsUseDeviceVoice = false)) }
        ModeChip("A voice on this device", voice.buttonsUseDeviceVoice, "buttonVoice-device") { onVoice(voice.copy(buttonsUseDeviceVoice = true)) }
    }
    Text(
        if (voice.buttonsUseDeviceVoice) "Every button, typed word and phrase uses the device voice, so a whole message sounds like one sentence."
        else "Buttons play their recorded voice. Typed words and phrases use the device voice, rate and pitch.",
        color = sheetInk.copy(alpha = 0.7f),
        fontSize = 14.sp,
    )
    val options = remember { choices() }
    if (options.isNotEmpty()) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState()).testTag("settingsVoicePicker")) {
            ModeChip("Device default", voice.voiceId.isEmpty(), "voice-default") { onVoice(voice.copy(voiceId = "")) }
            for (o in options) ModeChip(o.label, voice.voiceId == o.id, "voice-${o.id}") { onVoice(voice.copy(voiceId = o.id)) }
        }
    }
    StepRow("Rate", voice.rate, "settingsVoiceRate", { onVoice(voice.stepRate(-1)) }, { onVoice(voice.stepRate(+1)) })
    StepRow("Pitch", voice.pitch, "settingsVoicePitch", { onVoice(voice.stepPitch(-1)) }, { onVoice(voice.stepPitch(+1)) })
    TextButton(onClick = onTry, modifier = Modifier.testTag("settingsVoiceTry")) {
        Text("Try it: “${com.davidgeorgehope.hopesvoice.data.VoiceSettings.SAMPLE}”", color = sheetInk, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun StepRow(label: String, value: Double, tag: String, onLess: () -> Unit, onMore: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.testTag(tag)) {
        Text("$label ${"%.2f".format(value)}×", modifier = Modifier.weight(1f), color = sheetInk)
        ModeChip("−", false, "$tag-less", onLess)
        androidx.compose.foundation.layout.Spacer(Modifier.size(8.dp))
        ModeChip("+", false, "$tag-more", onMore)
    }
}

/** Settings: one row of color choices per word type (#1), shown while word-type colors are on. */
@Composable
private fun WordTypeColorRows(
    colors: Map<String, String>,
    onPick: (com.davidgeorgehope.hopesvoice.data.WordClass, String) -> Unit,
    onStandard: () -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    TextButton(onClick = { open = !open }, modifier = Modifier.testTag("settingsWordTypeColorsGroup")) {
        Text(if (open) "Word type colors ▲" else "Word type colors ▼", color = sheetInk, fontWeight = FontWeight.SemiBold)
    }
    if (!open) return
    for (wordClass in com.davidgeorgehope.hopesvoice.data.WordClass.entries) {
        val current = com.davidgeorgehope.hopesvoice.data.WordTypeColors.hex(wordClass, colors)
        Text(wordClass.title, color = sheetInk, fontSize = 15.sp)
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.horizontalScroll(rememberScrollState()).testTag("settingsWordTypeColor-${wordClass.importName}"),
        ) {
            val choices = (listOf(current) + com.davidgeorgehope.hopesvoice.data.WordTypeColors.PALETTE).distinct()
            for (hex in choices) {
                val chosen = hex == current
                androidx.compose.foundation.layout.Box(
                    modifier = Modifier
                        .size(48.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(androidx.compose.ui.graphics.Color(("FF" + hex).toLong(16)))
                        .border(if (chosen) 4.dp else 1.dp, if (chosen) sheetInk else sheetInk.copy(alpha = 0.3f), RoundedCornerShape(10.dp))
                        .clickable { onPick(wordClass, hex) }
                        .testTag("wordTypeColor-${wordClass.importName}-$hex")
                        .semantics { contentDescription = "${wordClass.title} color $hex" + if (chosen) ", chosen" else "" },
                )
            }
        }
    }
    if (com.davidgeorgehope.hopesvoice.data.WordTypeColors.hasCustomColors(colors)) {
        TextButton(onClick = onStandard, modifier = Modifier.testTag("settingsWordTypeColorsReset")) {
            Text("Use standard colors", color = sheetInk, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun ModeChip(label: String, active: Boolean, tag: String, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        colors = ButtonDefaults.buttonColors(
            containerColor = if (active) SpeakGreen else Tile,
            contentColor = if (active) androidx.compose.ui.graphics.Color.White else Ink,
        ),
        modifier = Modifier.heightIn(min = 48.dp).testTag(tag),
    ) { Text(label, fontWeight = FontWeight.SemiBold) }
}

@Composable
fun SearchSheet(
    state: BoardUiState,
    onSearch: (String) -> Unit,
    onPick: (SearchHit) -> Unit,
    onClose: () -> Unit,
) {
    var query by remember { mutableStateOf(state.searchQuery) }
    OverlaySheet(tag = "searchSheet", onClose = onClose) {
        Text("Find a word", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        OutlinedTextField(
            colors = sheetTextFieldColors(),
            value = query,
            onValueChange = {
                query = it
                onSearch(it)
            },
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 8.dp, bottom = 8.dp)
                .testTag("searchField"),
            singleLine = true,
            label = { Text("Search folders and words") },
        )
        if (query.isBlank() && state.recentSearches.isNotEmpty()) {
            Text("Recent", fontWeight = FontWeight.SemiBold, color = sheetInk)
            state.recentSearches.forEach { recent ->
                TextButton(
                    onClick = {
                        query = recent
                        onSearch(recent)
                    },
                    modifier = Modifier.testTag("recentSearch-$recent"),
                ) { Text(recent, color = sheetInk) }
            }
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 360.dp)
                .verticalScroll(rememberScrollState())
                .testTag("searchHits"),
        ) {
            state.searchHits.forEach { hit ->
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { onPick(hit) }
                        .padding(vertical = 8.dp)
                        .testTag("searchHit-${hit.id}"),
                ) {
                    Text(hit.label, fontWeight = FontWeight.SemiBold, color = sheetInk)
                    Text(hit.pathText, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
                }
            }
            if (query.isNotBlank() && state.searchHits.isEmpty()) {
                Text("No matching words or folders.", color = sheetInk.copy(alpha = 0.7f))
            }
        }
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeSearchButton")) {
                Text("Done", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
        }
    }
}

@Composable
private fun ChoiceRow(
    title: String,
    help: String,
    choices: List<Double>,
    selected: Double,
    tag: String,
    onPick: (Double) -> Unit,
) {
    Text(title, fontWeight = FontWeight.SemiBold, color = sheetInk)
    Text(help, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
    Row(
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.horizontalScroll(rememberScrollState()).testTag(tag),
    ) {
        choices.forEach { value ->
            val label = if (value == 0.0) "Off" else "${value}s"
            val active = selected == value || (value == 0.0 && selected == 0.0)
            Button(
                onClick = { onPick(value) },
                colors = ButtonDefaults.buttonColors(
                    containerColor = if (active) SpeakGreen else Tile,
                    contentColor = if (active) androidx.compose.ui.graphics.Color.White else Ink,
                ),
                modifier = Modifier.heightIn(min = 48.dp).testTag("$tag-$label"),
            ) { Text(label, fontWeight = FontWeight.SemiBold) }
        }
    }
}

@Composable
private fun AfterChoice(label: String, value: AfterWord, selected: AfterWord, onPick: (AfterWord) -> Unit) {
    val active = selected.kind == value.kind
    Button(
        onClick = { onPick(value) },
        colors = ButtonDefaults.buttonColors(
            containerColor = if (active) SpeakGreen else Tile,
            contentColor = if (active) androidx.compose.ui.graphics.Color.White else Ink,
        ),
        modifier = Modifier.heightIn(min = 48.dp).testTag("afterWord-$label"),
    ) { Text(label, fontWeight = FontWeight.SemiBold) }
}

@Composable
fun ButtonEditorSheet(
    draft: EditorDraft,
    onSave: (label: String, spoken: String, afterEncoded: String?) -> Unit,
    onHide: () -> Unit,
    onDelete: () -> Unit,
    onMove: (Int) -> Unit,
    onOpenFolder: () -> Unit,
    onSaveRecording: (ByteArray) -> Unit = {},
    onClearRecording: () -> Unit = {},
    onPlayRecording: () -> Unit = {},
    picturePath: String? = null,
    onSavePicture: (ByteArray) -> Unit = {},
    searchPictures: (String) -> List<Pair<com.davidgeorgehope.hopesvoice.data.WordCard, String?>> = { emptyList() },
    onUsePicture: (com.davidgeorgehope.hopesvoice.data.WordCard) -> Unit = {},
    buttonColorHex: String? = null,
    onButtonColor: (String?) -> Unit = {},
    onClose: () -> Unit,
) {
    var label by remember(draft.slug) { mutableStateOf(draft.label) }
    var spoken by remember(draft.slug) { mutableStateOf(draft.spoken) }
    var after by remember(draft.slug) { mutableStateOf(draft.afterEncoded) }
    var confirmDelete by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val recorder = remember(draft.slug) { ButtonVoiceRecorder(context) }
    var recording by remember(draft.slug) { mutableStateOf(false) }
    var recordError by remember(draft.slug) { mutableStateOf<String?>(null) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) {
            recordError = null
            recording = recorder.start()
            if (!recording) recordError = "Could not start recording."
        } else {
            recordError = "Microphone permission is needed to record a voice."
        }
    }
    fun startRecording() {
        val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            recordError = null
            recording = recorder.start()
            if (!recording) recordError = "Could not start recording."
        } else {
            permission.launch(Manifest.permission.RECORD_AUDIO)
        }
    }
    fun stopRecording() {
        val bytes = recorder.stop()
        recording = false
        if (bytes != null) onSaveRecording(bytes) else recordError = "Nothing was recorded."
    }
    OverlaySheet(tag = "buttonEditor", onClose = onClose) {
        // The editor grew (picture, color, voice), so it scrolls and Save stays reachable on a phone.
        Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
        Text(
            if (draft.isFolder) "Edit folder" else "Edit button",
            fontWeight = FontWeight.Bold,
            fontSize = 20.sp,
            color = sheetInk,
        )
        OutlinedTextField(
            colors = sheetTextFieldColors(),
            value = label,
            onValueChange = { label = it.take(40) },
            label = { Text("Label") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("editorLabel"),
        )
        EditorPictureSection(
            slug = draft.slug,
            label = label,
            currentPath = picturePath,
            onSavePicture = onSavePicture,
            searchPictures = searchPictures,
            onUsePicture = onUsePicture,
        )
        Text("Button color", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.padding(top = 12.dp))
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
        ) {
            TextButton(onClick = { onButtonColor(null) }, modifier = Modifier.testTag("editorColorStandard")) {
                Text("Board colors", color = sheetInk, fontWeight = FontWeight.SemiBold)
            }
            com.davidgeorgehope.hopesvoice.data.WordTypeColors.PALETTE.forEach { hex ->
                val picked = buttonColorHex.equals(hex, ignoreCase = true)
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor("#$hex")))
                        .border(if (picked) 4.dp else 1.dp, sheetInk, RoundedCornerShape(10.dp))
                        .clickable { onButtonColor(hex) }
                        .semantics { contentDescription = if (picked) "Color $hex, chosen" else "Color $hex" }
                        .testTag("editorColor-$hex"),
                )
            }
        }
        if (!draft.isFolder) {
            OutlinedTextField(
                colors = sheetTextFieldColors(),
                value = spoken,
                onValueChange = { spoken = it.take(80) },
                label = { Text("Spoken text") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("editorSpoken"),
            )
            Text("After this word", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.padding(top = 12.dp))
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
            ) {
                EditorAfter("Same as Settings", null, after) { after = it }
                EditorAfter("Stay here", "stay", after) { after = it }
                EditorAfter("Back one folder", "back", after) { after = it }
                EditorAfter("Return Home", "home", after) { after = it }
            }
            Text("Recorded voice", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.padding(top = 12.dp))
            Text(
                "Play this recording when the button is chosen, unless spoken text is set. Up to 30 seconds. If no recording is kept, the spoken word is used.",
                color = sheetInk.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
            ) {
                if (recording) {
                    Button(
                        onClick = { stopRecording() },
                        colors = ButtonDefaults.buttonColors(containerColor = sheetDanger),
                        modifier = Modifier.heightIn(min = 52.dp).testTag("stopRecordingButton"),
                    ) { Text("Stop and keep") }
                    TextButton(onClick = { recorder.cancel(); recording = false }, modifier = Modifier.testTag("cancelRecordingButton")) {
                        Text("Cancel", color = sheetInk, fontWeight = FontWeight.SemiBold)
                    }
                } else {
                    Button(
                        onClick = { startRecording() },
                        colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                        modifier = Modifier.heightIn(min = 52.dp).testTag("startRecordingButton"),
                    ) { Text(if (draft.hasRecordedVoice) "Record again" else "Record voice") }
                    if (draft.hasRecordedVoice) {
                        TextButton(onClick = onPlayRecording, modifier = Modifier.testTag("playRecordingButton")) {
                            Text("Play", color = sheetInk, fontWeight = FontWeight.SemiBold)
                        }
                        TextButton(onClick = onClearRecording, modifier = Modifier.testTag("removeRecordingButton")) {
                            Text("Remove recording", color = sheetDanger, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
            recordError?.let { Text(it, color = sheetDanger, modifier = Modifier.testTag("recordError")) }
        }
        Row(
            modifier = Modifier.padding(top = 12.dp).horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            TextButton(onClick = { onMove(-1) }, modifier = Modifier.testTag("editorMoveEarlier")) {
                Text("Move earlier", color = sheetInk, fontWeight = FontWeight.SemiBold)
            }
            TextButton(onClick = { onMove(1) }, modifier = Modifier.testTag("editorMoveLater")) {
                Text("Move later", color = sheetInk, fontWeight = FontWeight.SemiBold)
            }
            if (draft.isFolder) {
                TextButton(onClick = onOpenFolder, modifier = Modifier.testTag("editorOpenFolder")) {
                    Text("Open folder", color = sheetInk, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        if (confirmDelete) {
            Text("Remove this from the board on this device? This does not change the shared server board.", color = sheetDanger, modifier = Modifier.padding(top = 8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = onDelete, modifier = Modifier.testTag("confirmDeleteButton")) {
                    Text("Remove", color = sheetDanger, fontWeight = FontWeight.SemiBold)
                }
                TextButton(onClick = { confirmDelete = false }) { Text("Keep", color = sheetInk) }
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 8.dp)) {
                TextButton(onClick = onHide, modifier = Modifier.testTag("editorHide")) {
                    Text("Hide", color = sheetInk, fontWeight = FontWeight.SemiBold)
                }
                TextButton(onClick = { confirmDelete = true }, modifier = Modifier.testTag("editorDelete")) {
                    Text("Remove", color = sheetDanger, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        Row(modifier = Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(
                onClick = { onSave(label, spoken, after) },
                colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                modifier = Modifier.heightIn(min = 52.dp).testTag("editorSave"),
            ) { Text("Save", fontWeight = FontWeight.SemiBold) }
            TextButton(onClick = onClose, modifier = Modifier.heightIn(min = 48.dp).testTag("editorCancel")) {
                Text("Cancel", color = sheetInk, fontWeight = FontWeight.SemiBold)
            }
        }
    }
    }
}

@Composable
private fun EditorAfter(label: String, encoded: String?, selected: String?, onPick: (String?) -> Unit) {
    val active = selected == encoded
    Button(
        onClick = { onPick(encoded) },
        colors = ButtonDefaults.buttonColors(
            containerColor = if (active) SpeakGreen else Tile,
            contentColor = if (active) androidx.compose.ui.graphics.Color.White else Ink,
        ),
        modifier = Modifier.heightIn(min = 48.dp),
    ) { Text(label, fontWeight = FontWeight.SemiBold) }
}

@Composable
fun AddItemSheet(
    title: String,
    label: String,
    onAdd: (String, String?) -> Unit,
    onClose: () -> Unit,
    /** For a new folder button: folders it can open instead of making a new one (#174). */
    folderLinks: List<com.davidgeorgehope.hopesvoice.data.FolderLinkChoice> = emptyList(),
) {
    var text by remember { mutableStateOf("") }
    var link by remember { mutableStateOf<String?>(null) }
    OverlaySheet(tag = "addItemSheet", onClose = onClose) {
        Text(title, fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        OutlinedTextField(
            colors = sheetTextFieldColors(),
            value = text,
            onValueChange = { text = it.take(40) },
            label = { Text(label) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("addItemField"),
        )
        if (folderLinks.isNotEmpty()) {
            Text(
                com.davidgeorgehope.hopesvoice.data.FolderLinks.HEADING,
                fontWeight = FontWeight.SemiBold,
                color = sheetInk.copy(alpha = 0.7f),
                modifier = Modifier.padding(top = 12.dp),
            )
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 240.dp)
                    .verticalScroll(rememberScrollState())
                    .testTag("editorFolderLink"),
            ) {
                FolderLinkRow(com.davidgeorgehope.hopesvoice.data.FolderLinks.NEW_FOLDER, link == null, "folderLinkNew") { link = null }
                folderLinks.forEach { folder ->
                    FolderLinkRow(folder.name, link == folder.id, "folderLink-${folder.id}") {
                        // Like iOS, the button keeps its own label; an empty label takes the folder's name.
                        if (text.isBlank()) text = folder.name.take(40)
                        link = folder.id
                    }
                }
            }
        }
        Row(modifier = Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(
                onClick = { if (text.trim().isNotEmpty()) onAdd(text.trim(), link) },
                colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                modifier = Modifier.heightIn(min = 52.dp).testTag("addItemConfirm"),
            ) { Text("Add", fontWeight = FontWeight.SemiBold) }
            TextButton(onClick = onClose) { Text("Cancel", color = sheetInk, fontWeight = FontWeight.SemiBold) }
        }
    }
}

@Composable
private fun FolderLinkRow(name: String, selected: Boolean, tag: String, onPick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .selectable(selected = selected, role = androidx.compose.ui.semantics.Role.RadioButton, onClick = onPick)
            .testTag(tag),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        androidx.compose.material3.RadioButton(selected = selected, onClick = null)
        Text(name, color = sheetInk, modifier = Modifier.padding(start = 8.dp))
    }
}

@Composable
fun OverlaySheet(tag: String, onClose: () -> Unit, content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Ink.copy(alpha = 0.45f))
            .clickable(onClick = onClose)
            .testTag("${tag}Scrim"),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .widthIn(max = 560.dp)
                .clip(RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp))
                // Keep the sheet above the navigation bar (3-button or gesture) and clear of side bars (#199).
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom))
                .background(sheetBackground)
                .clickable(enabled = false, onClick = {})
                .padding(16.dp)
                .testTag(tag),
        ) {
            content()
        }
    }
}

@Composable
private fun SyncSettingsSection(
    state: BoardUiState,
    onSetToken: (String) -> Unit,
    onClearToken: () -> Unit,
    onSyncNow: () -> Unit,
    onSyncsHistory: (Boolean) -> Unit,
) {
    var tokenDraft by remember { mutableStateOf("") }
    Text("Board sync", fontWeight = FontWeight.SemiBold, color = sheetInk)
    Text(
        "Paste the family sync token to share this profile's board, pictures, and recorded voices with another device. The board on this tablet still works when you're offline.",
        color = sheetInk.copy(alpha = 0.7f),
        fontSize = 14.sp,
    )
    OutlinedTextField(
        colors = sheetTextFieldColors(),
        value = tokenDraft,
        onValueChange = { tokenDraft = it },
        modifier = Modifier.fillMaxWidth().testTag("syncTokenField"),
        singleLine = true,
        label = { Text(if (state.hasSyncToken) "Replace sync token" else "Sync token") },
        visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(),
    )
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
        Button(
            onClick = { onSetToken(tokenDraft); tokenDraft = "" },
            enabled = tokenDraft.isNotBlank(),
            modifier = Modifier.heightIn(min = 48.dp).testTag("saveSyncTokenButton"),
        ) { Text("Save token") }
        if (state.hasSyncToken) {
            TextButton(onClick = onClearToken, modifier = Modifier.heightIn(min = 48.dp).testTag("clearSyncTokenButton")) {
                Text("Turn sync off", color = sheetDanger, fontWeight = FontWeight.SemiBold)
            }
        }
        Button(
            onClick = onSyncNow,
            enabled = state.hasSyncToken,
            modifier = Modifier.heightIn(min = 48.dp).testTag("syncNowButton"),
        ) { Text("Sync now") }
    }
    Text(state.syncStatus, color = sheetInk, fontSize = 14.sp, modifier = Modifier.testTag("syncStatusText"))
    Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Text("Also sync spoken-message history", modifier = Modifier.weight(1f), color = sheetInk)
        TextButton(
            onClick = { onSyncsHistory(!state.syncsMessageHistory) },
            modifier = Modifier.testTag("syncHistoryToggle"),
        ) { Text(if (state.syncsMessageHistory) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk) }
    }
}

/** Settings > Message bar switches (#1), with the iOS titles; each shows On or Off and saves for this profile. */
@Composable
private fun MessageBarSwitchRows(
    bar: com.davidgeorgehope.hopesvoice.data.MessageBarSettings,
    onChange: (com.davidgeorgehope.hopesvoice.data.MessageBarSettings) -> Unit,
) {
    val titles = com.davidgeorgehope.hopesvoice.data.MessageBarSettings
    Column(modifier = Modifier.testTag("messageBarSettings")) {
        OnOffRow(titles.SPEAK_ON_TAP_TITLE, bar.speakOnTap, "speakOnTap") { onChange(bar.copy(speakOnTap = it)) }
        OnOffRow(titles.SPEAK_ON_BAR_TAP_TITLE, bar.speakOnBarTap, "speakOnBarTap") { onChange(bar.copy(speakOnBarTap = it)) }
        OnOffRow(titles.CLEAR_AFTER_SPEAK_TITLE, bar.clearAfterSpeak, "clearAfterSpeak") { onChange(bar.copy(clearAfterSpeak = it)) }
    }
}

@Composable
private fun OnOffRow(title: String, on: Boolean, tag: String, onChange: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, modifier = Modifier.weight(1f), color = sheetInk, fontWeight = FontWeight.SemiBold)
        TextButton(
            onClick = { onChange(!on) },
            modifier = Modifier.heightIn(min = 48.dp).testTag(tag).semantics { stateDescription = if (on) "On" else "Off" },
        ) {
            Text(if (on) "On" else "Off", fontWeight = FontWeight.Bold, color = sheetInk)
        }
    }
}

/** Settings: board background swatches or a typed color, and the message bar style (#169), as iOS Board settings. */
@Composable
private fun BoardLookRows(
    backgroundHex: String,
    barStyle: com.davidgeorgehope.hopesvoice.data.MessageBarStyle,
    onBackground: (String) -> Boolean,
    onBarStyle: (com.davidgeorgehope.hopesvoice.data.MessageBarStyle) -> Unit,
) {
    var typed by remember(backgroundHex) { mutableStateOf(backgroundHex) }
    var typo by remember(backgroundHex) { mutableStateOf(false) }
    Column(modifier = Modifier.testTag("settingsBoardLook")) {
        Text("Board background", fontWeight = FontWeight.SemiBold, color = sheetInk)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp)) {
            com.davidgeorgehope.hopesvoice.data.BoardLook.SWATCHES.forEach { (hex, name) ->
                val picked = backgroundHex == hex
                Box(
                    modifier = Modifier
                        .size(48.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor("#$hex")))
                        .border(if (picked) 4.dp else 1.dp, if (picked) androidx.compose.ui.graphics.Color(0xFF1A5FB4) else Ink, RoundedCornerShape(10.dp))
                        .clickable { onBackground(hex) }
                        .semantics { contentDescription = if (picked) "$name, chosen" else name }
                        .testTag("settingsBackground-$hex"),
                )
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 4.dp)) {
            OutlinedTextField(
                colors = sheetTextFieldColors(),
                value = typed,
                onValueChange = { typed = it.take(9); typo = false },
                label = { Text("Color code") },
                singleLine = true,
                modifier = Modifier.widthIn(max = 200.dp).testTag("settingsBackground"),
            )
            TextButton(onClick = { typo = !onBackground(typed) }, modifier = Modifier.testTag("settingsBackgroundApply")) {
                Text("Use", color = sheetInk, fontWeight = FontWeight.SemiBold)
            }
        }
        if (typo) Text("That is not a color code; the board keeps its color.", color = sheetDanger, modifier = Modifier.testTag("settingsBackgroundTypo"))
        Text("Message bar", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.padding(top = 8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
            ModeChip("Standard", barStyle == com.davidgeorgehope.hopesvoice.data.MessageBarStyle.STANDARD, "settingsMessageBarStyle-standard") {
                onBarStyle(com.davidgeorgehope.hopesvoice.data.MessageBarStyle.STANDARD)
            }
            ModeChip("Solid blue", barStyle == com.davidgeorgehope.hopesvoice.data.MessageBarStyle.COMPACT_BLUE, "settingsMessageBarStyle-compactBlue") {
                onBarStyle(com.davidgeorgehope.hopesvoice.data.MessageBarStyle.COMPACT_BLUE)
            }
        }
    }
}
