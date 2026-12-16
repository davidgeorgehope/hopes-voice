package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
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
import com.davidgeorgehope.hopesvoice.data.QuickPhrases
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

/**
 * Saved phrases (#164), each with its words' pictures from the board. Tap a phrase to say it; the + puts it on the
 * message bar. Caregivers can save the message bar, type a new phrase, or delete one. Same layout idea as iOS PhrasesSheet.
 */
@Composable
fun PhrasesSheet(
    state: BoardUiState,
    barText: String,
    pictures: (String) -> List<WordCard>,
    onSay: (String) -> Unit,
    onToBar: (String) -> Unit,
    onSave: (String) -> Boolean,
    onDelete: (String) -> Unit,
    onClose: () -> Unit,
) {
    val canEdit = state.isCaregiver
    var draft by remember { mutableStateOf("") }
    var justSaved by remember { mutableStateOf(false) }
    OverlaySheet(tag = "phrasesSheet", onClose = onClose) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Phrases", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk, modifier = Modifier.weight(1f))
            TextButton(onClick = onClose, modifier = Modifier.testTag("phrasesClose")) { Text("Done", color = sheetInk) }
        }
        if (canEdit && barText.isNotEmpty()) {
            Button(onClick = { justSaved = onSave(barText) || justSaved }, modifier = Modifier.fillMaxWidth().testTag("phrasesSaveBar")) {
                Text(if (justSaved) "Saved “$barText”" else "Save the message bar: “$barText”")
            }
        }
        Column(
            modifier = Modifier.fillMaxWidth().heightIn(max = 460.dp).verticalScroll(rememberScrollState()).padding(top = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (state.quickPhrases.isEmpty()) {
                Text("No phrases yet. Build a sentence on the message bar, then save it here.", color = sheetInk.copy(alpha = 0.7f))
            }
            state.quickPhrases.forEachIndexed { index, phrase ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 64.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(Tile)
                            .border(3.dp, sheetOutline, RoundedCornerShape(16.dp))
                            .clickable { onSay(phrase) }
                            .padding(horizontal = 14.dp, vertical = 10.dp)
                            .testTag("phrase-$index")
                            .semantics { contentDescription = "Say $phrase" },
                    ) {
                        val cards = remember(phrase, state.items) { pictures(phrase) }
                        val shown = cards.filter { state.imagePaths[it.slug] != null }
                        if (shown.isNotEmpty()) {
                            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                                for (card in shown) {
                                    androidx.compose.foundation.layout.Box(Modifier.size(40.dp)) {
                                        CachedPecsImage(path = state.imagePaths[card.slug], label = card.word)
                                    }
                                }
                            }
                        }
                        Text(phrase, fontWeight = FontWeight.Bold, fontSize = 22.sp, color = Ink)
                    }
                    Button(
                        onClick = { onToBar(phrase) },
                        modifier = Modifier.size(64.dp).testTag("phraseToBar-$index").semantics { contentDescription = "Put $phrase on the message bar" },
                    ) { Text("+", fontSize = 22.sp) }
                    if (canEdit) {
                        TextButton(
                            onClick = { onDelete(phrase) },
                            modifier = Modifier.testTag("phraseDelete-$index").semantics { contentDescription = "Delete $phrase" },
                        ) { Text("Delete", color = sheetInk) }
                    }
                }
            }
        }
        if (canEdit) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 8.dp)) {
                OutlinedTextField(
                    colors = sheetTextFieldColors(),
                    value = draft,
                    onValueChange = { draft = it },
                    placeholder = { Text("Type a new phrase") },
                    singleLine = true,
                    modifier = Modifier.weight(1f).testTag("phrasesNewField"),
                )
                Button(
                    onClick = { if (onSave(draft)) draft = "" },
                    enabled = QuickPhrases.clean(draft).isNotEmpty(),
                    modifier = Modifier.heightIn(min = 48.dp).testTag("phrasesAdd"),
                ) { Text("Add") }
            }
        }
    }
}
