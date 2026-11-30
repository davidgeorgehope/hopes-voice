package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import com.davidgeorgehope.hopesvoice.board.EditorDraft
import com.davidgeorgehope.hopesvoice.data.AfterWord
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
        Text("Spoken messages", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = Ink)
        if (groups.isEmpty()) {
            Text(
                "No spoken messages yet. Speak a sentence from the message bar to save it here.",
                color = Ink.copy(alpha = 0.7f),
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
                    Text(section.group.title, fontWeight = FontWeight.SemiBold, color = Ink, fontSize = 16.sp)
                    section.items.forEach { item ->
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(Tile)
                                .border(2.dp, Outline, RoundedCornerShape(12.dp))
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
                    Text("Clear history", color = ClearRed, fontWeight = FontWeight.SemiBold)
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeHistoryButton")) {
                Text("Done", fontWeight = FontWeight.SemiBold, color = Ink)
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
    onClose: () -> Unit,
) {
    OverlaySheet(tag = "settingsSheet", onClose = onClose) {
        Text("Touch and history", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = Ink)
        Text(
            "These settings are for this profile on this device.",
            color = Ink.copy(alpha = 0.7f),
            modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
        )
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 440.dp)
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
            Text("After a word", fontWeight = FontWeight.SemiBold, color = Ink)
            Text(
                "Where to go after a word is chosen. A button can override this.",
                color = Ink.copy(alpha = 0.7f),
                fontSize = 14.sp,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                AfterChoice("Stay here", AfterWord.STAY, state.afterWordDefault, onAfterWord)
                AfterChoice("Back one folder", AfterWord.BACK, state.afterWordDefault, onAfterWord)
                AfterChoice("Return Home", AfterWord.HOME, state.afterWordDefault, onAfterWord)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Keep spoken message history", modifier = Modifier.weight(1f), color = Ink, fontWeight = FontWeight.SemiBold)
                TextButton(
                    onClick = { onKeepHistory(!state.keepMessageHistory) },
                    modifier = Modifier.testTag("keepHistoryToggle"),
                ) {
                    Text(if (state.keepMessageHistory) "On" else "Off", fontWeight = FontWeight.Bold, color = Ink)
                }
            }
            if (state.keepMessageHistory && state.history.isNotEmpty()) {
                TextButton(onClick = onClearHistory, modifier = Modifier.testTag("settingsClearHistory")) {
                    Text("Clear history", color = ClearRed, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        Row(modifier = Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeSettingsButton")) {
                Text("Done", fontWeight = FontWeight.SemiBold, color = Ink)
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
    Text(title, fontWeight = FontWeight.SemiBold, color = Ink)
    Text(help, color = Ink.copy(alpha = 0.7f), fontSize = 14.sp)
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
    onClose: () -> Unit,
) {
    var label by remember(draft.slug) { mutableStateOf(draft.label) }
    var spoken by remember(draft.slug) { mutableStateOf(draft.spoken) }
    var after by remember(draft.slug) { mutableStateOf(draft.afterEncoded) }
    var confirmDelete by remember { mutableStateOf(false) }
    OverlaySheet(tag = "buttonEditor", onClose = onClose) {
        Text(
            if (draft.isFolder) "Edit folder" else "Edit button",
            fontWeight = FontWeight.Bold,
            fontSize = 20.sp,
            color = Ink,
        )
        OutlinedTextField(
            value = label,
            onValueChange = { label = it.take(40) },
            label = { Text("Label") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("editorLabel"),
        )
        if (!draft.isFolder) {
            OutlinedTextField(
                value = spoken,
                onValueChange = { spoken = it.take(80) },
                label = { Text("Spoken text") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("editorSpoken"),
            )
            Text("After this word", fontWeight = FontWeight.SemiBold, color = Ink, modifier = Modifier.padding(top = 12.dp))
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
            ) {
                EditorAfter("Same as Settings", null, after) { after = it }
                EditorAfter("Stay here", "stay", after) { after = it }
                EditorAfter("Back one folder", "back", after) { after = it }
                EditorAfter("Return Home", "home", after) { after = it }
            }
        }
        Row(
            modifier = Modifier.padding(top = 12.dp).horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            TextButton(onClick = { onMove(-1) }, modifier = Modifier.testTag("editorMoveEarlier")) {
                Text("Move earlier", color = Ink, fontWeight = FontWeight.SemiBold)
            }
            TextButton(onClick = { onMove(1) }, modifier = Modifier.testTag("editorMoveLater")) {
                Text("Move later", color = Ink, fontWeight = FontWeight.SemiBold)
            }
            if (draft.isFolder) {
                TextButton(onClick = onOpenFolder, modifier = Modifier.testTag("editorOpenFolder")) {
                    Text("Open folder", color = Ink, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        if (confirmDelete) {
            Text("Remove this from the board on this device? This does not change the shared server board.", color = ClearRed, modifier = Modifier.padding(top = 8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = onDelete, modifier = Modifier.testTag("confirmDeleteButton")) {
                    Text("Remove", color = ClearRed, fontWeight = FontWeight.SemiBold)
                }
                TextButton(onClick = { confirmDelete = false }) { Text("Keep", color = Ink) }
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 8.dp)) {
                TextButton(onClick = onHide, modifier = Modifier.testTag("editorHide")) {
                    Text("Hide", color = Ink, fontWeight = FontWeight.SemiBold)
                }
                TextButton(onClick = { confirmDelete = true }, modifier = Modifier.testTag("editorDelete")) {
                    Text("Remove", color = ClearRed, fontWeight = FontWeight.SemiBold)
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
                Text("Cancel", color = Ink, fontWeight = FontWeight.SemiBold)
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
    onAdd: (String) -> Unit,
    onClose: () -> Unit,
) {
    var text by remember { mutableStateOf("") }
    OverlaySheet(tag = "addItemSheet", onClose = onClose) {
        Text(title, fontWeight = FontWeight.Bold, fontSize = 20.sp, color = Ink)
        OutlinedTextField(
            value = text,
            onValueChange = { text = it.take(40) },
            label = { Text(label) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("addItemField"),
        )
        Row(modifier = Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(
                onClick = { if (text.trim().isNotEmpty()) onAdd(text.trim()) },
                colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                modifier = Modifier.heightIn(min = 52.dp).testTag("addItemConfirm"),
            ) { Text("Add", fontWeight = FontWeight.SemiBold) }
            TextButton(onClick = onClose) { Text("Cancel", color = Ink, fontWeight = FontWeight.SemiBold) }
        }
    }
}

@Composable
fun OverlaySheet(tag: String, onClose: () -> Unit, content: @Composable () -> Unit) {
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
                .background(Paper)
                .clickable(enabled = false, onClick = {})
                .padding(16.dp)
                .testTag(tag),
        ) {
            content()
        }
    }
}
