package com.davidgeorgehope.hopesvoice.ui

import kotlinx.coroutines.withTimeoutOrNull

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.data.BoardItem
import com.davidgeorgehope.hopesvoice.ui.theme.FolderFill
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper

/**
 * High-contrast PECS-style card: white paper, ink rim, picture on top, dark
 * label underneath, and a large hit target. Missing pictures use a letter
 * placeholder instead of a broken-image mark.
 */
@Composable
fun PecsBoardTile(
    item: BoardItem,
    imagePath: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    holdToSelectSeconds: Double = 0.0,
) {
    val isFolder = item is BoardItem.Folder
    val shape = RoundedCornerShape(if (isFolder) 10.dp else 12.dp)
    val kind = if (isFolder) "Folder" else "Word"
    val selectModifier = if (holdToSelectSeconds > 0 && !isFolder) {
        Modifier.pointerInput(holdToSelectSeconds, onClick) {
            detectTapGestures(
                onPress = {
                    val releasedEarly = withTimeoutOrNull((holdToSelectSeconds * 1000).toLong()) {
                        tryAwaitRelease()
                        true
                    }
                    if (releasedEarly == null) onClick()
                },
            )
        }
    } else {
        Modifier.clickable(onClick = onClick)
    }
    Column(
        modifier = modifier
            .aspectRatio(1f, matchHeightConstraintsFirst = false)
            .heightIn(min = 88.dp)
            .clip(shape)
            .background(Paper)
            .border(3.dp, Outline, shape)
            .then(selectModifier)
            .testTag("tile-${item.slug}")
            .semantics { contentDescription = "$kind ${item.displayName}" },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (isFolder) {
            Box(
                Modifier
                    .padding(top = 4.dp)
                    .fillMaxWidth(0.42f)
                    .height(8.dp)
                    .clip(RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp))
                    .background(FolderFill)
                    .border(1.dp, Outline, RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp)),
            )
        } else {
            Spacer(Modifier.height(6.dp))
        }
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .padding(horizontal = 6.dp, vertical = 2.dp),
            contentAlignment = Alignment.Center,
        ) {
            CachedPecsImage(path = imagePath, label = item.displayName)
        }
        Text(
            text = item.displayName,
            color = Ink,
            fontWeight = FontWeight.Black,
            fontSize = 16.sp,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 5.dp, vertical = 6.dp),
        )
    }
}

@Composable
fun CachedPecsImage(
    path: String?,
    label: String,
    modifier: Modifier = Modifier,
) {
    val bitmap = remember(path) {
        if (path.isNullOrBlank()) {
            null
        } else {
            runCatching { BitmapFactory.decodeFile(path) }.getOrNull()
        }
    }
    if (bitmap != null) {
        Image(
            bitmap = bitmap.asImageBitmap(),
            contentDescription = null,
            modifier = modifier
                .fillMaxSize()
                .padding(2.dp),
            contentScale = ContentScale.Fit,
        )
    } else {
        PecsPlaceholder(label = label, modifier = modifier.fillMaxSize())
    }
}

@Composable
fun PecsPlaceholder(
    label: String,
    modifier: Modifier = Modifier,
) {
    val letter = label.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "•"
    Box(
        modifier = modifier
            .padding(6.dp)
            .clip(RoundedCornerShape(8.dp))
            .background(FolderFill.copy(alpha = 0.55f)),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = letter,
            color = Ink.copy(alpha = 0.7f),
            fontWeight = FontWeight.Black,
            fontSize = 28.sp,
            textAlign = TextAlign.Center,
        )
    }
}
