package com.joshc.netlock.ui

import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalView

/**
 * The same feedback moments as the iOS app: a light tick for a choice, a
 * success tap for a PIN or a new layer, and a rejection tap for a wrong PIN.
 */
class Haptics(private val view: View) {
    private fun play(constant: Int) {
        try {
            view.performHapticFeedback(constant)
        } catch (error: Exception) {
            // No vibrator on this phone; the visual change still shows.
        }
    }

    /** Tab changes, toggles, wizard steps and each PIN digit. */
    fun selection() = play(HapticFeedbackConstants.CLOCK_TICK)

    fun success() = play(
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            HapticFeedbackConstants.CONFIRM
        } else {
            HapticFeedbackConstants.LONG_PRESS
        }
    )

    fun error() = play(
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            HapticFeedbackConstants.REJECT
        } else {
            HapticFeedbackConstants.LONG_PRESS
        }
    )
}

@Composable
fun rememberHaptics(): Haptics {
    val view = LocalView.current
    return remember(view) { Haptics(view) }
}
