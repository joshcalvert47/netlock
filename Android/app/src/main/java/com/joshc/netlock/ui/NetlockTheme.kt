package com.joshc.netlock.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

/** Corner radius for cards and large panels. */
val RadiusCard = 22.dp

/** Corner radius for medium controls. */
val RadiusMedium = 18.dp

/** Corner radius for small tiles and fields. */
val RadiusSmall = 14.dp

/**
 * The iOS palette, carried over one colour at a time: a deep navy field with a
 * pale blue shield. Blue carries the healthy state, orange warns and red
 * reports a gap.
 */
@Immutable
data class Palette(
    val dark: Boolean,
    val accent: Color,
    val accentSoft: Color,
    val navy: Color,
    val orange: Color,
    val red: Color,
    val ink: Color,
    val body: Color,
    val hairline: Color,
    val track: Color,
    val surface: Color,
    val card: Color,
    val cardLine: Color,
    val background: Color,
    val backgroundTop: Color
)

private val LightPalette = Palette(
    dark = false,
    accent = Color(0xFF2666EB),
    accentSoft = Color(0xFF99C2FF),
    navy = Color(0xFF0D173D),
    orange = Color(0xFFFF9500),
    red = Color(0xFFFF3B30),
    ink = Color(0xFF14161C),
    body = Color(0xFF5A6272),
    hairline = Color(0x1414161C),
    track = Color(0x1A14161C),
    surface = Color(0xFFF1F2F6),
    card = Color(0xFFFFFFFF),
    cardLine = Color(0xFFD6E0F5),
    background = Color(0xFFE6F0FF),
    backgroundTop = Color(0xFFEDF5FF)
)

private val DarkPalette = Palette(
    dark = true,
    accent = Color(0xFF6BA8FF),
    accentSoft = Color(0xFF99C2FF),
    navy = Color(0xFF0D173D),
    orange = Color(0xFFFF9F0A),
    red = Color(0xFFFF453A),
    ink = Color(0xFFF2F4FA),
    body = Color(0xFFA6AFC2),
    hairline = Color(0x1FFFFFFF),
    track = Color(0x1AFFFFFF),
    surface = Color(0xFF1E2433),
    card = Color(0xFF171F45),
    cardLine = Color(0x1FFFFFFF),
    background = Color(0xFF080F2B),
    backgroundTop = Color(0xFF121F4D)
)

val LocalPalette = staticCompositionLocalOf { LightPalette }

/** The palette for the current system setting. Only valid inside NetlockTheme. */
val palette: Palette
    @Composable get() = LocalPalette.current

@Composable
fun NetlockTheme(content: @Composable () -> Unit) {
    val p = if (isSystemInDarkTheme()) DarkPalette else LightPalette

    val colors = if (p.dark) {
        darkColorScheme(
            primary = p.accent,
            onPrimary = Color.White,
            primaryContainer = p.accent.copy(alpha = 0.22f),
            onPrimaryContainer = p.ink,
            secondary = p.body,
            onSecondary = Color.White,
            background = p.background,
            onBackground = p.ink,
            surface = p.card,
            onSurface = p.ink,
            surfaceVariant = p.surface,
            onSurfaceVariant = p.body,
            error = p.red,
            onError = Color.White,
            outline = p.cardLine
        )
    } else {
        lightColorScheme(
            primary = p.accent,
            onPrimary = Color.White,
            primaryContainer = p.accent.copy(alpha = 0.14f),
            onPrimaryContainer = p.ink,
            secondary = p.body,
            onSecondary = Color.White,
            background = p.background,
            onBackground = p.ink,
            surface = p.card,
            onSurface = p.ink,
            surfaceVariant = p.surface,
            onSurfaceVariant = p.body,
            error = p.red,
            onError = Color.White,
            outline = p.cardLine
        )
    }

    CompositionLocalProvider(LocalPalette provides p) {
        MaterialTheme(colorScheme = colors, content = content)
    }
}
