package com.joshc.netlock.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val LightColors = lightColorScheme(
    primary = Color(0xFF166B45),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFCDEBD9),
    onPrimaryContainer = Color(0xFF0E3F29),
    secondary = Color(0xFF5B6158),
    background = Color(0xFFF3F1EA),
    onBackground = Color(0xFF1B1D19),
    surface = Color.White,
    onSurface = Color(0xFF1B1D19),
    surfaceVariant = Color(0xFFE7E5DC),
    onSurfaceVariant = Color(0xFF47483F),
    error = Color(0xFFB3261E)
)

private val DarkColors = darkColorScheme(
    primary = Color(0xFF7FD9A8),
    onPrimary = Color(0xFF00391F),
    primaryContainer = Color(0xFF0D4C31),
    onPrimaryContainer = Color(0xFFCDEBD9),
    secondary = Color(0xFFBFC7BA),
    background = Color(0xFF12140F),
    onBackground = Color(0xFFE4E3DA),
    surface = Color(0xFF1B1E18),
    onSurface = Color(0xFFE4E3DA),
    surfaceVariant = Color(0xFF2A2E26),
    onSurfaceVariant = Color(0xFFC4C8BC),
    error = Color(0xFFF2B8B5),
    onError = Color(0xFF601410)
)

@Composable
fun NetlockTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = if (isSystemInDarkTheme()) DarkColors else LightColors,
        content = content
    )
}
