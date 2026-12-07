package com.davidgeorgehope.hopesvoice.ui

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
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
import com.davidgeorgehope.hopesvoice.data.BoundedCache
import com.davidgeorgehope.hopesvoice.data.ButtonDisplay
import com.davidgeorgehope.hopesvoice.data.CellStyle
import com.davidgeorgehope.hopesvoice.data.TileLayout
import com.davidgeorgehope.hopesvoice.ui.theme.FolderFill
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

fun hexColor(hex: String, fallback: Color): Color {
    val value = hex.trim().trimStart('#')
    if (value.length != 6) return fallback
    return try {
        Color(android.graphics.Color.parseColor("#$value"))
    } catch (_: Exception) {
        fallback
    }
}

/**
 * Bounded, downsampled decode so a cheap tablet does not keep every full-size
 * photo in memory. Evicted bitmaps are dropped for GC rather than recycled,
 * so a still-visible tile cannot point at a recycled buffer.
 */
object DecodedBitmapCache {
    private val memory = BoundedCache(
        maxEntries = BoundedCache.TILE_CACHE_ENTRIES,
        maxBytes = BoundedCache.TILE_CACHE_BYTES,
        sizeOf = { bitmap: android.graphics.Bitmap -> bitmap.byteCount },
    )

    /** The decoded bitmap when it is already in memory, else null (never decodes). */
    fun peek(path: String, maxEdge: Int = BoundedCache.DEFAULT_MAX_EDGE): android.graphics.Bitmap? =
        memory.get(BoundedCache.cacheKey(path, maxEdge))?.takeIf { !it.isRecycled }

    fun decode(path: String, maxEdge: Int = BoundedCache.DEFAULT_MAX_EDGE): android.graphics.Bitmap? {
        val key = BoundedCache.cacheKey(path, maxEdge)
        memory.get(key)?.let { if (!it.isRecycled) return it }
        // A "#r<n>" suffix marks a replaced picture so the cache key changes; the file is the same.
        val path = path.substringBefore('#')
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val plan = BoundedCache.decodePlan(bounds.outWidth, bounds.outHeight, maxEdge)
        val decoded = BitmapFactory.decodeFile(
            path,
            BitmapFactory.Options().apply { inSampleSize = plan.sample },
        ) ?: return null
        // The decoder can only halve; scale the rest so the picture is held at the size the tile draws it.
        val bitmap = if (decoded.width == plan.width && decoded.height == plan.height) decoded
        else android.graphics.Bitmap.createScaledBitmap(decoded, plan.width, plan.height, true)
        return memory.put(key, bitmap)
    }
}

/**
 * High-contrast PECS-style card: white paper, ink or Fitzgerald rim, picture
 * on top (or below the word), dark label, and a large hit target. Missing
 * pictures use a letter placeholder instead of a broken-image mark.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PecsBoardTile(
    item: BoardItem,
    imagePath: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    holdToSelectSeconds: Double = 0.0,
    style: CellStyle = CellStyle.DEFAULT,
    display: ButtonDisplay = ButtonDisplay.DEFAULT,
    highlighted: Boolean = false,
    scanHighlighted: Boolean = false,
    onLongClick: (() -> Unit)? = null,
    comingSoon: Boolean = false,
    phoneCellWidth: Double? = null,
    imageEdge: Int = BoundedCache.DEFAULT_MAX_EDGE,
) {
    val isFolder = item is BoardItem.Folder
    val shape = RoundedCornerShape(if (isFolder) 10.dp else 12.dp)
    val kind = if (isFolder) "Folder" else "Word"
    val fill = hexColor(style.backgroundHex, Paper)
    val rim = when {
        scanHighlighted -> androidx.compose.ui.graphics.Color.Yellow
        highlighted -> SpeakGreen
        else -> hexColor(style.borderHex, Outline)
    }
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
    } else if (onLongClick != null) {
        Modifier.combinedClickable(onClick = onClick, onLongClick = onLongClick)
    } else {
        Modifier.clickable(onClick = onClick)
    }
    Column(
        modifier = modifier
            .then(
                // On a phone the grid gives the cell its height (iOS compact rules, #181); elsewhere it stays square.
                if (phoneCellWidth != null) Modifier else Modifier.aspectRatio(1f, matchHeightConstraintsFirst = false).heightIn(min = 88.dp),
            )
            .then(if (comingSoon) Modifier.alpha(0.45f) else Modifier)
            .clip(shape)
            .background(fill)
            .border(if (highlighted) 5.dp else 3.dp, rim, shape)
            .then(selectModifier)
            .testTag("tile-${item.slug}")
            .semantics { contentDescription = if (comingSoon) "$kind ${item.displayName}, coming soon" else "$kind ${item.displayName}" },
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
                    .border(1.dp, rim, RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp)),
            )
        } else if (phoneCellWidth == null) {
            Spacer(Modifier.height(6.dp))
        }
        if (display.wordAbovePicture && display.content.showsWord) {
            TileLabel(item = item, display = display, phoneCellWidth = phoneCellWidth)
        }
        if (display.content.showsPicture) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(
                        horizontal = if (phoneCellWidth != null) 5.dp else 6.dp,
                        vertical = if (phoneCellWidth != null) 5.dp else 2.dp,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                CachedPecsImage(path = imagePath, label = item.displayName, maxEdge = imageEdge)
            }
        } else {
            Spacer(Modifier.weight(1f))
        }
        if (!display.wordAbovePicture && display.content.showsWord) {
            TileLabel(item = item, display = display, phoneCellWidth = phoneCellWidth)
        }
    }
}

@Composable
private fun TileLabel(item: BoardItem, display: ButtonDisplay, phoneCellWidth: Double? = null) {
    val name = item.displayName
    // Phone: 15 sp, shrunk so the longest piece of the word fits before it is cut, two lines, slim padding (iOS compact, #181).
    val base = if (phoneCellWidth != null) TileLayout.TITLE_SIZE else 16.0
    val size = base * display.textSize.scale * (phoneCellWidth?.let { TileLayout.labelScale(name, it, base * display.textSize.scale) } ?: 1.0)
    Text(
        text = name,
        color = Ink,
        fontWeight = FontWeight.Black,
        fontSize = size.sp,
        textAlign = TextAlign.Center,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 5.dp, vertical = if (phoneCellWidth != null) TileLayout.LABEL_VERTICAL_PADDING.dp else 6.dp),
    )
}

@Composable
fun CachedPecsImage(
    path: String?,
    label: String,
    modifier: Modifier = Modifier,
    maxEdge: Int = BoundedCache.DEFAULT_MAX_EDGE,
) {
    // A picture already decoded draws at once; otherwise it decodes off the main thread and the tile redraws when it
    // lands, like iOS's thumbnail cache, so opening a folder does not wait on its pictures.
    val state = remember(path, maxEdge) { mutableStateOf(path?.let { DecodedBitmapCache.peek(it, maxEdge) }) }
    val settled = remember(path, maxEdge) { mutableStateOf(path.isNullOrBlank() || state.value != null) }
    LaunchedEffect(path, maxEdge) {
        if (!settled.value && path != null) {
            state.value = withContext(Dispatchers.Default) { runCatching { DecodedBitmapCache.decode(path, maxEdge) }.getOrNull() }
            settled.value = true
        }
    }
    val bitmap = state.value
    if (bitmap == null && !settled.value) {
        Box(modifier = modifier.fillMaxSize())
    } else if (bitmap != null) {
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
