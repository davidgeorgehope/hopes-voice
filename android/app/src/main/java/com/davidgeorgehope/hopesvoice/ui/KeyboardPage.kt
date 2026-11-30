package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import com.davidgeorgehope.hopesvoice.data.TypingSpeak
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Cream
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Paper
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

@Composable
fun KeyboardPage(
    state: BoardUiState,
    onType: (String) -> Unit,
    onBackspace: () -> Unit,
    onClear: () -> Unit,
    onSpeak: () -> Unit,
    onAddToBar: () -> Unit,
    onAcceptSuggestion: (String) -> Unit,
    onClose: () -> Unit,
) {
    val big = state.typingSpeak.bigKeys
    val keyHeight = if (big) 64.dp else 48.dp
    val rows = listOf(
        listOf("q", "w", "e", "r", "t", "y", "u", "i", "o", "p"),
        listOf("a", "s", "d", "f", "g", "h", "j", "k", "l"),
        listOf("z", "x", "c", "v", "b", "n", "m", "'"),
    )
    val punctuation = listOf("." to "key-period", "," to "key-comma", "?" to "key-question", "!" to "key-exclamation")
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Cream)
            .padding(10.dp)
            .testTag("keyboardPage"),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("keyboardClose")) { Text("Close", fontWeight = FontWeight.Bold, color = Ink) }
            Text(
                text = state.keyboardText.ifEmpty { "Type a word" },
                modifier = Modifier
                    .weight(1f)
                    .background(Paper, RoundedCornerShape(12.dp))
                    .border(2.dp, Ink.copy(alpha = 0.3f), RoundedCornerShape(12.dp))
                    .padding(horizontal = 12.dp, vertical = 14.dp)
                    .testTag("keyboardText"),
                color = if (state.keyboardText.isEmpty()) Ink.copy(alpha = 0.45f) else Ink,
                fontWeight = FontWeight.Black,
                fontSize = 22.sp,
                maxLines = 2,
            )
            Button(
                onClick = onSpeak,
                colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                modifier = Modifier.heightIn(min = 56.dp).testTag("keyboardSpeak"),
            ) { Text("Speak", fontWeight = FontWeight.Bold) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth().testTag("keyboardPredictions")) {
            if (state.keyboardSuggestions.isEmpty()) {
                Spacer(Modifier.height(48.dp))
            } else {
                state.keyboardSuggestions.forEach { word ->
                    Button(
                        onClick = { onAcceptSuggestion(word) },
                        colors = ButtonDefaults.buttonColors(containerColor = Tile, contentColor = Ink),
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("prediction-$word"),
                    ) { Text(word, fontWeight = FontWeight.Bold, maxLines = 1) }
                }
            }
        }
        rows.forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.fillMaxWidth()) {
                row.forEach { letter ->
                    KeyButton(letter, Modifier.weight(1f).height(keyHeight), "key-$letter") { onType(letter) }
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.fillMaxWidth()) {
            punctuation.forEach { (mark, tag) ->
                KeyButton(mark, Modifier.weight(1f).height(keyHeight), tag, TypingSpeak.punctuationName(mark) ?: mark) { onType(mark) }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.fillMaxWidth()) {
            Button(
                onClick = onClear,
                colors = ButtonDefaults.buttonColors(containerColor = ClearRed),
                modifier = Modifier.weight(1.2f).height(keyHeight).testTag("keyboardClear"),
            ) { Text("Clear", fontWeight = FontWeight.Bold) }
            KeyButton("space", Modifier.weight(3f).height(keyHeight), "keySpace", "Space") { onType(" ") }
            Button(
                onClick = onBackspace,
                colors = ButtonDefaults.buttonColors(containerColor = Tile, contentColor = Ink),
                modifier = Modifier.weight(1.2f).height(keyHeight).testTag("keyBackspace"),
            ) { Text("Back", fontWeight = FontWeight.Bold, color = Ink) }
            Button(
                onClick = onAddToBar,
                colors = ButtonDefaults.buttonColors(containerColor = Ink),
                modifier = Modifier.weight(1.2f).height(keyHeight).testTag("keyboardAddToBar"),
            ) { Text("Add", fontWeight = FontWeight.Bold) }
        }
    }
}

@Composable
private fun KeyButton(label: String, modifier: Modifier, tag: String, spoken: String? = null, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        colors = ButtonDefaults.buttonColors(containerColor = Ink),
        modifier = modifier.testTag(tag),
        shape = RoundedCornerShape(10.dp),
    ) {
        Text(
            text = label,
            fontWeight = FontWeight.Black,
            fontSize = if (label.length > 1) 16.sp else 22.sp,
            textAlign = TextAlign.Center,
        )
    }
}
