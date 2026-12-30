package com.joshc.netlock.data

import android.content.Context
import android.content.Intent
import android.provider.AlarmClock

/**
 * A short self-control timer for the child phone. While it is active, the App
 * lock service sends distracting apps home. Phone, Messages, Contacts, Clock,
 * Calculator, Settings and Netlock stay usable so the child can still call
 * home and end focus. The timer ends by itself when the end time passes.
 */
object FocusMode {
    private const val PREFS = "netlock"
    private const val KEY_END = "focusModeEndAt"
    private const val KEY_START = "focusModeStartAt"

    const val DEFAULT_MINUTES = 30
    const val MIN_MINUTES = 5
    const val MAX_MINUTES = 180

    private val essentialPackages = setOf(
        "com.android.dialer",
        "com.google.android.dialer",
        "com.android.contacts",
        "com.google.android.contacts",
        "com.android.mms",
        "com.google.android.apps.messaging",
        "com.samsung.android.messaging",
        "com.android.deskclock",
        "com.google.android.deskclock",
        "com.samsung.android.app.clockpack",
        "com.android.calculator2",
        "com.google.android.calculator",
        "com.sec.android.app.popupcalculator"
    )

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun endAt(context: Context): Long = prefs(context).getLong(KEY_END, 0L)

    fun isActive(context: Context, now: Long = System.currentTimeMillis()): Boolean {
        val end = endAt(context)
        if (end <= now) {
            if (end > 0L) finish(context, end)
            return false
        }
        return true
    }

    /** Saves a finished session to today's focus minutes, once. */
    private fun finish(context: Context, endedAt: Long) {
        val p = prefs(context)
        val start = p.getLong(KEY_START, 0L)
        val minutes = if (start > 0L && endedAt > start) {
            ((endedAt - start + 59_999L) / 60_000L).toInt()
        } else {
            0
        }
        p.edit().remove(KEY_END).remove(KEY_START).apply()
        if (minutes > 0) Stats.recordFocus(minutes)
    }

    fun remainingMillis(context: Context, now: Long = System.currentTimeMillis()): Long {
        if (!isActive(context, now)) return 0L
        return (endAt(context) - now).coerceAtLeast(0L)
    }

    fun start(context: Context, minutes: Int = DEFAULT_MINUTES) {
        val now = System.currentTimeMillis()
        val current = endAt(context)
        if (current > now) finish(context, now)
        val length = minutes.coerceIn(MIN_MINUTES, MAX_MINUTES)
        val end = now + length * 60_000L
        prefs(context).edit().putLong(KEY_START, now).putLong(KEY_END, end).apply()
    }

    fun stop(context: Context) {
        val now = System.currentTimeMillis()
        val end = endAt(context)
        if (end > 0L) finish(context, minOf(now, end))
        else prefs(context).edit().remove(KEY_END).remove(KEY_START).apply()
    }

    /** True while focus is on and this package is a launchable app that is not allowed. */
    fun blocks(context: Context, packageName: String): Boolean {
        if (!isActive(context) || isExempt(context, packageName)) return false
        return try {
            context.packageManager.getLaunchIntentForPackage(packageName) != null
        } catch (error: Exception) {
            false
        }
    }

    private fun isExempt(context: Context, packageName: String): Boolean {
        if (packageName == context.packageName) return true
        if (packageName == "com.android.systemui" || packageName == "com.android.settings") return true
        if (packageName.contains("launcher", ignoreCase = true)) return true
        if (packageName in essentialPackages) return true

        val manager = context.packageManager
        val intents = listOf(
            Intent(Intent.ACTION_DIAL),
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_MESSAGING),
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_CONTACTS),
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_CALCULATOR),
            Intent(AlarmClock.ACTION_SHOW_ALARMS)
        )
        for (intent in intents) {
            val resolved = try {
                intent.resolveActivity(manager)
            } catch (error: Exception) {
                null
            }
            if (resolved?.packageName == packageName) return true
        }
        return false
    }
}
