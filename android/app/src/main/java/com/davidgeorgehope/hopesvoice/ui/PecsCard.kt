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
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.runtime.remember
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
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
    hasFixedHeight: Boolean = phoneCellWidth != null,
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
                // On a phone (#181) or landscape imported board (#213) the grid gives the cell its height; elsewhere it stays square.
                if (hasFixedHeight) Modifier else Modifier.aspectRatio(1f, matchHeightConstraintsFirst = false).heightIn(min = 88.dp),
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

/** Share of the measured room a label may use, so rounding never pushes its last letter out (#200). */
private const val LABEL_FIT_MARGIN = 0.94

/** Smallest share of the requested size a label shrinks to so the whole word still fits its tile. */
private const val LABEL_MIN_HEIGHT_SCALE = 0.25

@Composable
private fun TileLabel(item: BoardItem, display: ButtonDisplay, phoneCellWidth: Double? = null) {
    val name = item.displayName
    // 15 sp on a phone, 16 sp elsewhere, times the text-size setting.
    val base = if (phoneCellWidth != null) TileLayout.TITLE_SIZE else 16.0
    val requested = base * display.textSize.scale
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val pad = if (phoneCellWidth != null) TileLayout.LABEL_HORIZONTAL_PADDING else 5.0
    val vpad = if (phoneCellWidth != null) TileLayout.LABEL_VERTICAL_PADDING else 6.0
    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
        val roomPx = with(density) { maxWidth.toPx() - (pad * 2).dp.toPx() }
        val roomHeightPx = if (constraints.hasBoundedHeight) with(density) { maxHeight.toPx() - (vpad * 2).dp.toPx() } else Float.POSITIVE_INFINITY
        // Shrink so the longest piece that cannot wrap (words break only at spaces, hyphens and slashes) fits on one
        // line, measured with the real font. Otherwise Compose breaks a word between letters, e.g. "dow" / "n" (#200).
        // Phones used an estimate (#181); measuring is exact on phones, tablets and recents tiles alike.
        // A big text size on a small tablet tile can also leave the label less height than one line; Compose then draws
        // the line as "do..." even when it fits the width, so the label shrinks to the height it has too.
        val scale = remember(name, requested, roomPx, roomHeightPx, density.fontScale) {
            val pieces = name.split(' ', '-', '/').filter { it.isNotEmpty() }
            fun fits(s: Double): Boolean {
                val style = TextStyle(fontWeight = FontWeight.Black, fontSize = (requested * s).sp)
                val widest = pieces.maxOfOrNull { piece ->
                    measurer.measure(text = piece, style = style, softWrap = false, maxLines = 1).size.width.toDouble()
                } ?: 0.0
                val lineHeight = measurer.measure(text = name, style = style, softWrap = false, maxLines = 1).size.height.toDouble()
                val widthOk = widest <= 0.0 || roomPx <= 0f || widest <= roomPx * LABEL_FIT_MARGIN
                val heightOk = lineHeight <= 0.0 || roomHeightPx <= 0f || lineHeight <= roomHeightPx
                return widthOk && heightOk
            }
            when {
                fits(1.0) -> 1.0
                else -> {
                    // Measure at each candidate size instead of scaling the full-size width: with Android's nonlinear
                    // font scaling, small text is drawn wider than a linear shrink predicts, which left "do..." (#200).
                    var lo = LABEL_MIN_HEIGHT_SCALE
                    var hi = 1.0
                    if (fits(lo)) {
                        repeat(8) {
                            val mid = (lo + hi) / 2
                            if (fits(mid)) lo = mid else hi = mid
                        }
                    }
                    lo
                }
            }
        }
        Text(
            text = name,
            color = Ink,
            fontWeight = FontWeight.Black,
            fontSize = (requested * scale).sp,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 5.dp, vertical = if (phoneCellWidth != null) TileLayout.LABEL_VERTICAL_PADDING.dp else 6.dp),
        )
    }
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
