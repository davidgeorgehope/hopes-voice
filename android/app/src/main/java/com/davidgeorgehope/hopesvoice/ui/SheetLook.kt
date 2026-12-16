package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.TextFieldColors
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper

/**
 * Colors of the sheets that slide up over the board (Settings, Help, History, and the other OverlaySheet panels, plus the
 * PIN pad). On a light board they are the original paper and ink. On a dark board (the default black, or charcoal) they
 * turn dark with light text, so a sheet no longer flashes white over the dark board (#201). Tiles and chips inside a
 * sheet keep their own paper fills and ink text.
 */
data class SheetLook(
    val dark: Boolean,
    val background: Color,
    val ink: Color,
    val danger: Color,
    val outline: Color,
) {
    companion object {
        val LIGHT = SheetLook(dark = false, background = Paper, ink = Ink, danger = ClearRed, outline = Outline)

        /** Same cut the board uses for its own text: a canvas darker than 0.4 luminance gets light text. */
        const val DARK_BELOW = 0.4f

        fun forBoard(boardBackgroundHex: String): SheetLook {
            val hex = boardBackgroundHex.trim().removePrefix("#")
            val canvas = if (hex.length == 6) {
                runCatching { Color(android.graphics.Color.parseColor("#$hex")) }.getOrDefault(Color.Black)
            } else {
                Color.Black
            }
            return if (canvas.luminance() < DARK_BELOW) DARK else LIGHT
        }

        val DARK = SheetLook(
            dark = true,
            background = Color(0xFF1E1E1E),
            ink = Color(0xFFF2F2F2),
            danger = Color(0xFFFF8A80),
            outline = Color(0xFFBDBDBD),
        )
    }
}

val LocalSheetLook = staticCompositionLocalOf { SheetLook.LIGHT }

/** Text and icon color on a sheet: ink on a light sheet, near-white on a dark one. */
val sheetInk: Color
    @Composable
    @ReadOnlyComposable
    get() = LocalSheetLook.current.ink

/** Error and delete color on a sheet. */
val sheetDanger: Color
    @Composable
    @ReadOnlyComposable
    get() = LocalSheetLook.current.danger

/** Border color on a sheet. */
val sheetOutline: Color
    @Composable
    @ReadOnlyComposable
    get() = LocalSheetLook.current.outline

/** Card color of a sheet. */
val sheetBackground: Color
    @Composable
    @ReadOnlyComposable
    get() = LocalSheetLook.current.background

/** Provides [look] to the sheets drawn inside [content], with a matching Material color scheme on a dark board. */
@Composable
fun ProvideSheetLook(look: SheetLook, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalSheetLook provides look) {
        if (look.dark) {
            MaterialTheme(
                colorScheme = darkColorScheme(
                    primary = Color(0xFF7FD1A4),
                    onPrimary = Color(0xFF00391C),
                    background = look.background,
                    onBackground = look.ink,
                    surface = look.background,
                    onSurface = look.ink,
                    surfaceVariant = Color(0xFF2C2C2C),
                    onSurfaceVariant = Color(0xFFD0D0D0),
                    error = look.danger,
                    outline = look.outline,
                ),
                content = content,
            )
        } else {
            content()
        }
    }
}

/** Outlined text field colors that follow the sheet look. */
@Composable
fun sheetTextFieldColors(): TextFieldColors = OutlinedTextFieldDefaults.colors(
    focusedTextColor = sheetInk,
    unfocusedTextColor = sheetInk,
    cursorColor = sheetInk,
    focusedBorderColor = sheetInk,
    unfocusedBorderColor = sheetOutline,
    focusedLabelColor = sheetInk,
    unfocusedLabelColor = sheetInk.copy(alpha = 0.7f),
)
