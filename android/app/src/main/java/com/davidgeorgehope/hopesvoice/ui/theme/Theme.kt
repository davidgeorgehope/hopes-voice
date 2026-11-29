package com.davidgeorgehope.hopesvoice.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val Cream = Color(0xFFFFF8F0)
val Paper = Color(0xFFFFFFFF)
val Ink = Color(0xFF1A1A1A)
val Tile = Color(0xFFFFFFF8)
val FolderFill = Color(0xFFFFF3C4)
val SpeakGreen = Color(0xFF1F7A4D)
val ClearRed = Color(0xFF8B2E2E)
val Outline = Color(0xFF2C2C2C)

private val LightColors = lightColorScheme(
    primary = SpeakGreen,
    onPrimary = Color.White,
    background = Cream,
    onBackground = Ink,
    surface = Cream,
    onSurface = Ink,
    error = ClearRed,
    onError = Color.White,
)

@Composable
fun HopesVoiceTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = LightColors,
        content = content,
    )
}
