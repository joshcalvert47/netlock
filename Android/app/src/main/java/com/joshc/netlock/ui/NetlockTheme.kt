package com.joshc.netlock.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val Green = Color(0xFF166B45)
private val GreenLight = Color(0xFF0E3F29)
private val Sand = Color(0xFFF3F1EA)

private val NetlockColors = lightColorScheme(
    primary = Green,
    onPrimary = Color.White,
    primaryContainer = Color(0xFFCDEBD9),
    onPrimaryContainer = GreenLight,
    secondary = Color(0xFF5B6158),
    background = Sand,
    onBackground = Color(0xFF1B1D19),
    surface = Color.White,
    onSurface = Color(0xFF1B1D19),
    surfaceVariant = Color(0xFFE7E5DC),
    onSurfaceVariant = Color(0xFF47483F),
    error = Color(0xFFB3261E)
)

@Composable
fun NetlockTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = NetlockColors, content = content)
}
