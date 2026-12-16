package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

@Composable
fun WordFormsSheet(
    state: BoardUiState,
    onPick: (String) -> Unit,
    onClose: () -> Unit,
) {
    val card = state.formsCard ?: return
    OverlaySheet(tag = "wordFormsSheet", onClose = onClose) {
        Text(
            text = "Word forms for ${card.word}",
            fontWeight = FontWeight.Bold,
            fontSize = 20.sp,
            color = sheetInk,
            modifier = Modifier.testTag("wordFormsTitle"),
        )
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 420.dp)
                .verticalScroll(rememberScrollState())
                .padding(top = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            state.formsRows.forEach { row ->
                row.title?.let { title ->
                    Text(title, fontWeight = FontWeight.SemiBold, color = sheetInk, fontSize = 16.sp)
                }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                ) {
                    row.forms.forEach { form ->
                        Button(
                            onClick = { onPick(form) },
                            colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                            modifier = Modifier
                                .heightIn(min = 56.dp)
                                .testTag("form-$form"),
                        ) {
                            Text(form, fontWeight = FontWeight.Bold, fontSize = 18.sp)
                        }
                    }
                }
            }
        }
        Row(modifier = Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeFormsButton")) {
                Text("Cancel", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
        }
    }
}

@Composable
fun PageButtonsRow(
    state: BoardUiState,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
) {
    if (!state.paging.showButtons) return
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 6.dp)
            .testTag("pageButtons"),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Button(
            onClick = onPrevious,
            enabled = state.page > 0,
            colors = ButtonDefaults.buttonColors(containerColor = Tile, contentColor = Ink),
            modifier = Modifier.weight(1f).heightIn(min = 52.dp).testTag("previousPageButton"),
        ) { Text("Previous", fontWeight = FontWeight.Bold, color = sheetInk) }
        Text(
            text = state.pageLabel,
            fontWeight = FontWeight.SemiBold,
            color = sheetInk,
            modifier = Modifier.padding(top = 14.dp).testTag("pageLabel"),
        )
        Button(
            onClick = onNext,
            enabled = state.page + 1 < state.pageCount,
            colors = ButtonDefaults.buttonColors(containerColor = Tile, contentColor = Ink),
            modifier = Modifier.weight(1f).heightIn(min = 52.dp).testTag("nextPageButton"),
        ) { Text("Next", fontWeight = FontWeight.Bold, color = sheetInk) }
    }
}
