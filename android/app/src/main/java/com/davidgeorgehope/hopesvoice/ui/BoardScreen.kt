package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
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
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.data.BoardSource
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Cream
import com.davidgeorgehope.hopesvoice.ui.theme.FolderFill
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

/**
 * v0 board shell: message bar at the top (Speak, Backspace, Clear), optional Home
 * when a folder is open, then a grid of core words and folders.
 *
 * Home uses six columns so core-word rows stay in a fixed order on every device.
 * Inside a folder the grid is four columns on a tablet-width screen and three
 * on a phone, as a first stand-in for the later per-board column setting.
 */
@Composable
fun BoardScreen(
    state: BoardUiState,
    onTapItem: (BoardItem) -> Unit,
    onSpeak: () -> Unit,
    onTapBar: () -> Unit,
    onBackspace: () -> Unit,
    onClear: () -> Unit,
    onHome: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Cream)
            .padding(horizontal = 12.dp, vertical = 8.dp)
            .testTag("boardScreen"),
    ) {
        Text(
            text = state.title,
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            color = Ink,
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 4.dp)
                .testTag("boardTitle"),
        )
        if (state.source == BoardSource.FIXTURE) {
            Text(
                text = "Using the built-in starter board (offline or the server did not answer).",
                style = MaterialTheme.typography.bodySmall,
                color = Ink.copy(alpha = 0.7f),
                modifier = Modifier.testTag("fixtureBanner"),
            )
        }
        MessageBarRow(
            state = state,
            onSpeak = onSpeak,
            onTapBar = onTapBar,
            onBackspace = onBackspace,
            onClear = onClear,
        )
        if (!state.isHome) {
            TextButton(
                onClick = onHome,
                modifier = Modifier
                    .testTag("homeButton")
                    .semantics { contentDescription = "Home" },
            ) {
                Text("Home")
            }
        }
        if (state.loading && state.items.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
        } else {
            BoardGrid(
                items = state.items,
                isHome = state.isHome,
                onTapItem = onTapItem,
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
            )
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
}

@Composable
private fun MessageBarRow(
    state: BoardUiState,
    onSpeak: () -> Unit,
    onTapBar: () -> Unit,
    onBackspace: () -> Unit,
    onClear: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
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
                    Text(
                        text = chip.spokenText,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(Cream)
                            .border(1.dp, Outline, RoundedCornerShape(8.dp))
                            .padding(horizontal = 10.dp, vertical = 8.dp)
                            .testTag("chip-${chip.id}"),
                        fontSize = 18.sp,
                        fontWeight = FontWeight.Medium,
                        color = Ink,
                    )
                }
            }
        }
        BarButton(label = "Speak", color = SpeakGreen, tag = "speakButton", onClick = onSpeak)
        BarButton(label = "Backspace", color = Outline, tag = "backspaceButton", onClick = onBackspace)
        BarButton(label = "Clear", color = ClearRed, tag = "clearButton", onClick = onClear)
    }
}

@Composable
private fun BarButton(label: String, color: androidx.compose.ui.graphics.Color, tag: String, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        colors = ButtonDefaults.buttonColors(containerColor = color, contentColor = androidx.compose.ui.graphics.Color.White),
        modifier = Modifier
            .heightIn(min = 56.dp)
            .widthIn(min = 88.dp)
            .testTag(tag)
            .semantics { contentDescription = label },
    ) {
        Text(label, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun BoardGrid(
    items: List<BoardItem>,
    isHome: Boolean,
    onTapItem: (BoardItem) -> Unit,
    modifier: Modifier = Modifier,
) {
    BoxWithConstraints(modifier = modifier) {
        val columns = if (isHome) CoreWords.COLUMNS_PER_ROW else if (maxWidth >= 600.dp) 4 else 3
        val rows = items.chunked(columns)
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            rows.forEach { row ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    row.forEach { item ->
                        BoardTile(
                            item = item,
                            onClick = { onTapItem(item) },
                            modifier = Modifier.weight(1f),
                        )
                    }
                    repeat(columns - row.size) {
                        Spacer(Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

@Composable
private fun BoardTile(
    item: BoardItem,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val isFolder = item is BoardItem.Folder
    val background = if (isFolder) FolderFill else Tile
    val kind = if (isFolder) "Folder" else "Word"
    Box(
        modifier = modifier
            .aspectRatio(1f, matchHeightConstraintsFirst = false)
            .heightIn(min = 72.dp)
            .clip(RoundedCornerShape(if (isFolder) 10.dp else 14.dp))
            .background(background)
            .border(2.dp, Outline, RoundedCornerShape(if (isFolder) 10.dp else 14.dp))
            .clickable(onClick = onClick)
            .padding(6.dp)
            .testTag("tile-${item.slug}")
            .semantics { contentDescription = "$kind ${item.displayName}" },
        contentAlignment = Alignment.Center,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (isFolder) {
                Box(
                    Modifier
                        .fillMaxWidth(0.45f)
                        .height(8.dp)
                        .clip(RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp))
                        .background(Outline.copy(alpha = 0.35f)),
                )
                Spacer(Modifier.height(4.dp))
            }
            Text(
                text = item.displayName,
                color = Ink,
                fontWeight = FontWeight.SemiBold,
                fontSize = 16.sp,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
