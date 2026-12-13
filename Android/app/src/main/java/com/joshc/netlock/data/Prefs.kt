package com.joshc.netlock.data

import android.content.Context
import android.content.SharedPreferences

/**
 * The few flags the app owns. They mirror the iOS `UserDefaults` keys so the two
 * apps behave the same way: the filter is wanted, or it is paused on purpose.
 */
object Prefs {
    private const val NAME = "netlock"

    const val KEY_WANTED = "filterWanted"
    const val KEY_PAUSED = "paused"
    const val KEY_REVOKED = "revoked"
    const val KEY_SCHEDULED = "scheduledPause"

    private lateinit var prefs: SharedPreferences

    fun init(context: Context) {
        prefs = context.getSharedPreferences(NAME, Context.MODE_PRIVATE)
    }

    var wanted: Boolean
        get() = prefs.getBoolean(KEY_WANTED, false)
        set(value) = prefs.edit().putBoolean(KEY_WANTED, value).apply()

    var paused: Boolean
        get() = prefs.getBoolean(KEY_PAUSED, false)
        set(value) = prefs.edit().putBoolean(KEY_PAUSED, value).apply()

    var revoked: Boolean
        get() = prefs.getBoolean(KEY_REVOKED, false)
        set(value) = prefs.edit().putBoolean(KEY_REVOKED, value).apply()

    /** True while quiet hours hold the filter down, so they can lift it again. */
    var scheduled: Boolean
        get() = prefs.getBoolean(KEY_SCHEDULED, false)
        set(value) = prefs.edit().putBoolean(KEY_SCHEDULED, value).apply()
}
