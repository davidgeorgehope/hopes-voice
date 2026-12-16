package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.ChecklistItem
import com.davidgeorgehope.hopesvoice.data.HelpHint
import com.davidgeorgehope.hopesvoice.data.HelpTopics
import com.davidgeorgehope.hopesvoice.data.KioskGuidance
import com.davidgeorgehope.hopesvoice.data.SwitchScanMode
import com.davidgeorgehope.hopesvoice.data.SwitchScanSettings
import com.davidgeorgehope.hopesvoice.data.SwitchScanner
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

@Composable
fun ChecklistSheet(
    state: BoardUiState,
    onToggle: (ChecklistItem) -> Unit,
    onSkip: () -> Unit,
    onDismissForGood: () -> Unit,
    onOpenHelp: () -> Unit,
) {
    OverlaySheet(tag = "checklistSheet", onClose = onSkip) {
        Text("Getting started", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        Text(
            "A short list for caregivers. Kid mode never shows this.",
            color = sheetInk.copy(alpha = 0.7f),
            modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
        )
        Column(
            modifier = Modifier.fillMaxWidth().heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            ChecklistItem.entries.forEach { item ->
                val done = item.encode() in state.checklistCompleted
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(Tile)
                        .clickable { onToggle(item) }
                        .padding(12.dp)
                        .testTag("checklist-${item.encode()}")
                        .semantics { contentDescription = "${item.title}. ${item.detail}" },
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(if (done) "Done" else "To do", fontWeight = FontWeight.Bold, color = Ink, modifier = Modifier.width(64.dp))
                    Column(Modifier.weight(1f)) {
                        Text(item.title, fontWeight = FontWeight.SemiBold, color = Ink)
                        Text(item.detail, color = Ink.copy(alpha = 0.7f), fontSize = 14.sp)
                    }
                }
            }
        }
        Row(modifier = Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TextButton(onClick = onOpenHelp, modifier = Modifier.testTag("checklistOpenHelp")) {
                Text("Open Help", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
            TextButton(onClick = onSkip, modifier = Modifier.testTag("checklistSkip")) {
                Text("Skip for now", color = sheetInk)
            }
            TextButton(onClick = onDismissForGood, modifier = Modifier.testTag("checklistDismiss")) {
                Text("Don't show again", color = sheetInk)
            }
        }
    }
}

@Composable
fun HelpSheet(onClose: () -> Unit) {
    OverlaySheet(tag = "helpSheet", onClose = onClose) {
        Text("Help", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        Text(
            "Short steps for caregivers. The board stays simple in kid mode.",
            color = sheetInk.copy(alpha = 0.7f),
            modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
        )
        Column(
            modifier = Modifier.fillMaxWidth().heightIn(max = 440.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            HelpTopics.ALL.forEach { topic ->
                Column(modifier = Modifier.testTag("helpTopic-${topic.id}").semantics { contentDescription = topic.title }) {
                    Text(topic.title, fontWeight = FontWeight.SemiBold, color = sheetInk, fontSize = 18.sp)
                    topic.steps.forEachIndexed { index, step ->
                        Text("${index + 1}. $step", color = sheetInk, modifier = Modifier.padding(top = 4.dp))
                    }
                    Text(topic.caption, color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp, modifier = Modifier.padding(top = 6.dp))
                }
            }
        }
        Row(modifier = Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeHelpButton")) {
                Text("Done", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
        }
    }
}

@Composable
fun HintBanner(text: String, onDismiss: () -> Unit, onDontShow: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 8.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(Paper)
            .border(2.dp, sheetOutline, RoundedCornerShape(12.dp))
            .padding(12.dp)
            .testTag("helpHintBanner")
            .semantics { contentDescription = text },
    ) {
        Text(text, color = sheetInk, fontWeight = FontWeight.SemiBold)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TextButton(onClick = onDismiss, modifier = Modifier.testTag("hintDismiss")) { Text("OK", color = sheetInk, fontWeight = FontWeight.Bold) }
            TextButton(onClick = onDontShow, modifier = Modifier.testTag("hintDontShow")) { Text("Don't show again", color = sheetInk) }
        }
    }
}

@Composable
fun RecentsRow(
    state: BoardUiState,
    onTap: (BoardItem) -> Unit,
    scanHighlightId: String?,
) {
    if (state.recentItems.isEmpty()) return
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 8.dp)
            .testTag("recentsRow")
            .semantics { contentDescription = "Recents" },
    ) {
        Text("Recents", fontWeight = FontWeight.Bold, color = sheetInk, fontSize = 16.sp, modifier = Modifier.padding(bottom = 4.dp))
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.horizontalScroll(rememberScrollState()).heightIn(min = 48.dp),
        ) {
            state.recentItems.forEach { item ->
                val id = "recentWord-${item.slug}"
                PecsBoardTile(
                    comingSoon = item.slug in state.comingSoon || "folder:${item.slug}" in state.comingSoon,
                    item = item,
                    imagePath = state.imagePaths[item.slug],
                    onClick = { onTap(item) },
                    holdToSelectSeconds = if (state.isEditing) 0.0 else state.holdToSelectSeconds,
                    style = state.styles[item.slug] ?: com.davidgeorgehope.hopesvoice.data.CellStyle.DEFAULT,
                    display = state.display,
                    scanHighlighted = scanHighlightId == id,
                    modifier = Modifier.width(96.dp).aspectRatio(1f).then(
                        if (scanHighlightId == id) Modifier.testTag("scanHighlight") else Modifier
                    ),
                )
            }
        }
    }
}

@Composable
fun SwitchScanSetupSheet(
    settings: SwitchScanSettings,
    onHeard: (String) -> Unit,
    onSave: (SwitchScanSettings) -> Unit,
    onClose: () -> Unit,
) {
    var step by remember { mutableIntStateOf(0) }
    var heard by remember { mutableStateOf("") }
    var draft by remember { mutableStateOf(settings) }
    OverlaySheet(tag = "switchScanSetup", onClose = onClose) {
        when (step) {
            0 -> {
                Text("Press your switch now", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk, modifier = Modifier.testTag("scanSetupTitle"))
                Text("Any switch or keyboard key works. If you cannot press one right now, you can use the Space bar.", color = sheetInk.copy(alpha = 0.7f))
                if (heard.isNotEmpty()) {
                    Text("Heard: ${displayKey(heard)}", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.testTag("scanSetupHeard").padding(top = 8.dp))
                }
                Button(
                    onClick = { draft = draft.copy(selectKey = "space"); heard = "space"; step = 1 },
                    modifier = Modifier.padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupUseSpace"),
                ) { Text("Use the Space bar") }
                if (heard.isNotEmpty()) {
                    Button(
                        onClick = { draft = draft.copy(selectKey = heard); step = 1; heard = "" },
                        colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                        modifier = Modifier.padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupSelectNext"),
                    ) { Text("Next") }
                }
            }
            1 -> {
                Text("If you have a second switch, press it now", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk, modifier = Modifier.testTag("scanSetupTitle"))
                Text("A second switch moves the highlight. If you have only one, the highlight can move by itself.", color = sheetInk.copy(alpha = 0.7f))
                if (heard.isNotEmpty()) {
                    Text("Heard: ${displayKey(heard)}", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.testTag("scanSetupHeard").padding(top = 8.dp))
                }
                Button(
                    onClick = { draft = draft.copy(nextKey = "return", mode = SwitchScanMode.AUTO); onSave(draft.copy(mode = SwitchScanMode.AUTO, nextKey = "return")); },
                    modifier = Modifier.padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupOneSwitch"),
                ) { Text("I only have one") }
                Button(
                    onClick = { draft = draft.copy(nextKey = "return"); step = 2 },
                    modifier = Modifier.padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupUseReturn"),
                ) { Text("Use the Enter key") }
                if (heard.isNotEmpty() && heard != draft.selectKey) {
                    Button(
                        onClick = { draft = draft.copy(nextKey = heard); step = 2 },
                        colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                        modifier = Modifier.padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupNextNext"),
                    ) { Text("Next") }
                }
            }
            else -> {
                Text("How should the highlight move?", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk, modifier = Modifier.testTag("scanSetupTitle"))
                Text("You can change this later in Settings.", color = sheetInk.copy(alpha = 0.7f))
                Button(
                    onClick = { onSave(draft.copy(mode = SwitchScanMode.AUTO)) },
                    colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupAuto"),
                ) { Text("Moves by itself") }
                Button(
                    onClick = { onSave(draft.copy(mode = SwitchScanMode.STEP)) },
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 48.dp).testTag("scanSetupStep"),
                ) { Text("I press to move") }
            }
        }
        TextButton(onClick = onClose, modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp).testTag("scanSetupCancel")) {
            Text("Cancel", color = sheetInk)
        }
    }
}

private fun displayKey(key: String): String = when (SwitchScanner.normalizedKey(key)) {
    "space" -> "Space"
    "return" -> "Enter"
    "tab" -> "Tab"
    "right" -> "Right arrow"
    "left" -> "Left arrow"
    else -> key
}

@Composable
fun scanHighlightModifier(active: Boolean): Modifier =
    if (active) {
        Modifier
            .border(6.dp, androidx.compose.ui.graphics.Color.Yellow, RoundedCornerShape(12.dp))
            .testTag("scanHighlight")
            .semantics { contentDescription = "Scanning highlight" }
    } else Modifier
