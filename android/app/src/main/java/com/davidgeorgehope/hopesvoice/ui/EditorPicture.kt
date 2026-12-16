package com.davidgeorgehope.hopesvoice.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.media.ExifInterface
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import com.davidgeorgehope.hopesvoice.data.PhotoCrop
import com.davidgeorgehope.hopesvoice.data.PhotoPrep
import com.davidgeorgehope.hopesvoice.data.WordCard
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max

/** Android bitmap side of [PhotoPrep]: upright intake and the framed square JPEG. */
object PhotoBitmaps {
    fun intake(context: Context, uri: Uri, maxSide: Int = PhotoPrep.INTAKE_MAX_SIDE): Bitmap? = runCatching {
        val resolver = context.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
        val raw = resolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return null
        val degrees = resolver.openInputStream(uri)?.use {
            when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } ?: 0f
        val longest = max(raw.width, raw.height)
        val scale = if (longest > maxSide) maxSide.toFloat() / longest else 1f
        if (degrees == 0f && scale == 1f) return raw
        val m = Matrix().apply { postScale(scale, scale); postRotate(degrees) }
        Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
    }.getOrNull()

    fun square(image: Bitmap, crop: PhotoCrop, side: Int = PhotoPrep.SIDE): Bitmap {
        val r = PhotoPrep.cropRect(image.width, image.height, crop)
        val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val src = android.graphics.Rect(r.x.toInt(), r.y.toInt(), (r.x + r.width).toInt(), (r.y + r.height).toInt())
        Canvas(out).apply {
            drawColor(android.graphics.Color.WHITE)
            drawBitmap(image, src, android.graphics.Rect(0, 0, side, side), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        return out
    }

    fun buttonPicture(image: Bitmap, crop: PhotoCrop): ByteArray {
        val out = ByteArrayOutputStream()
        square(image, crop).compress(Bitmap.CompressFormat.JPEG, PhotoPrep.JPEG_QUALITY, out)
        return out.toByteArray()
    }
}

/**
 * Button editor picture row (#167): a library photo, a camera photo framed in a
 * square, or a picture already on the board.
 */
@Composable
fun EditorPictureSection(
    slug: String,
    label: String,
    currentPath: String?,
    onSavePicture: (ByteArray) -> Unit,
    searchPictures: (String) -> List<Pair<WordCard, String?>>,
    onUsePicture: (WordCard) -> Unit,
) {
    val context = LocalContext.current
    var framing by remember(slug) { mutableStateOf<Bitmap?>(null) }
    var crop by remember(slug) { mutableStateOf(PhotoCrop()) }
    var finding by remember(slug) { mutableStateOf(false) }
    var query by remember(slug) { mutableStateOf("") }
    var error by remember(slug) { mutableStateOf<String?>(null) }
    var cameraUri by remember(slug) { mutableStateOf<Uri?>(null) }

    fun startFraming(uri: Uri?) {
        if (uri == null) return
        val image = PhotoBitmaps.intake(context, uri)
        if (image == null) error = "That photo could not be opened." else {
            error = null; finding = false; crop = PhotoCrop(); framing = image
        }
    }
    val library = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { startFraming(it) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { taken ->
        if (taken) startFraming(cameraUri)
    }

    Text("Picture", fontWeight = FontWeight.SemiBold, color = sheetInk, modifier = Modifier.padding(top = 12.dp))
    val image = framing
    if (image != null) {
        val preview = remember(image, crop) { PhotoBitmaps.square(image, crop, side = 360) }
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.fillMaxWidth()) {
            Box(
                modifier = Modifier
                    .size(220.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .border(2.dp, sheetInk, RoundedCornerShape(12.dp))
                    .testTag("photoCropWell")
                    .pointerInput(image) {
                        detectDragGestures { change, drag ->
                            change.consume()
                            crop = PhotoPrep.clamped(
                                crop.copy(
                                    offsetX = crop.offsetX + drag.x / size.width,
                                    offsetY = crop.offsetY + drag.y / size.height,
                                ),
                                image.width,
                                image.height,
                            )
                        }
                    },
            ) {
                Image(bitmap = preview.asImageBitmap(), contentDescription = "Framed photo", modifier = Modifier.size(220.dp))
            }
            Text("Drag to move. Slide to zoom.", color = sheetInk.copy(alpha = 0.7f), fontSize = 14.sp)
            Slider(
                value = crop.zoom.toFloat(),
                onValueChange = { crop = PhotoPrep.clamped(crop.copy(zoom = it.toDouble()), image.width, image.height) },
                valueRange = 1f..PhotoCrop.MAX_ZOOM.toFloat(),
                modifier = Modifier.fillMaxWidth().testTag("photoZoom"),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                    onClick = { onSavePicture(PhotoBitmaps.buttonPicture(image, crop)); framing = null },
                    colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                    modifier = Modifier.heightIn(min = 52.dp).testTag("photoUse"),
                ) { Text("Use photo") }
                TextButton(onClick = { framing = null }, modifier = Modifier.testTag("photoCancel")) {
                    Text("Cancel", color = sheetInk, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        return
    }
    // Wraps rather than scrolls sideways, so every picture choice is on screen on a phone.
    @OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
    androidx.compose.foundation.layout.FlowRow(
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.padding(top = 4.dp),
    ) {
        CachedPecsImage(path = currentPath, label = label, modifier = Modifier.size(64.dp).testTag("editorPicture"))
        Button(
            onClick = { library.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
            modifier = Modifier.heightIn(min = 52.dp).testTag("editorChoosePhoto"),
        ) { Text("Choose photo") }
        Button(
            onClick = {
                val dir = File(context.cacheDir, "editor-photos").apply { mkdirs() }
                val file = File(dir, "camera.jpg")
                val uri = FileProvider.getUriForFile(context, context.packageName + ".editorphotos", file)
                cameraUri = uri
                try { camera.launch(uri) } catch (_: Exception) { error = "No camera app is available." }
            },
            modifier = Modifier.heightIn(min = 52.dp).testTag("editorTakePhoto"),
        ) { Text("Take photo") }
        Button(
            onClick = { finding = !finding },
            modifier = Modifier.heightIn(min = 52.dp).testTag("editorFindPicture"),
        ) { Text(if (finding) "Close search" else "Find a picture") }
    }
    error?.let { Text(it, color = sheetDanger, modifier = Modifier.testTag("pictureError")) }
    if (finding) {
        OutlinedTextField(
            colors = sheetTextFieldColors(),
            value = query,
            onValueChange = { query = it.take(40) },
            label = { Text("Search pictures") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(top = 4.dp).testTag("pictureSearchField"),
        )
        val results = remember(query) { searchPictures(query) }
        if (results.isEmpty()) Text("No pictures match.", color = sheetInk.copy(alpha = 0.7f))
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
        ) {
            results.forEach { (card, path) ->
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(androidx.compose.ui.graphics.Color.White)
                        .border(1.dp, sheetInk.copy(alpha = 0.3f), RoundedCornerShape(10.dp))
                        .clickable { onUsePicture(card); finding = false }
                        .padding(6.dp)
                        .testTag("pictureResult-${card.slug}"),
                ) {
                    CachedPecsImage(path = path, label = card.word, modifier = Modifier.size(72.dp))
                    Text(card.word, color = sheetInk, fontSize = 14.sp)
                }
            }
        }
    }
}
