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
    const val KEY_ONBOARDING_DONE = "didCompleteOnboarding"
    const val KEY_ADULT_FILTER = "adultFilterOn"
    const val KEY_GAMBLING_FILTER = "gamblingFilterOn"
    const val KEY_RECONNECT_AT = "reconnectAt"
    const val KEY_ALLOW_OTHER_VPN = "allowOtherVPN"
    const val KEY_SAFE_SEARCH = "safeSearch"
    const val KEY_SKIN_MASK = "skinMaskOn"
    const val KEY_APP_LOCK_WANTED = "appLockServiceWanted"
    const val KEY_PARENT_ONLY = "parentOnlySettings"

    private lateinit var prefs: SharedPreferences

    fun init(context: Context) {
        prefs = context.getSharedPreferences(NAME, Context.MODE_PRIVATE)
        // Android cannot mask images without breaking HTTPS, so clear old values.
        if (prefs.getBoolean(KEY_SKIN_MASK, false)) {
            prefs.edit().putBoolean(KEY_SKIN_MASK, false).apply()
        }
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

    /** When Netlock will try to reconnect after another VPN took the slot. */
    var reconnectAt: Long
        get() = prefs.getLong(KEY_RECONNECT_AT, 0L)
        set(value) = prefs.edit().putLong(KEY_RECONNECT_AT, value).apply()

    /** Off by default. When on, another VPN may run for 1 hour before Netlock reconnects. */
    var allowOtherVPN: Boolean
        get() = prefs.getBoolean(KEY_ALLOW_OTHER_VPN, false)
        set(value) = prefs.edit().putBoolean(KEY_ALLOW_OTHER_VPN, value).apply()

    /** True when the bundled adult blocklist is applied by the filter VPN. */
    var adultFilter: Boolean
        get() = prefs.getBoolean(KEY_ADULT_FILTER, true)
        set(value) = prefs.edit().putBoolean(KEY_ADULT_FILTER, value).apply()

    /** True when the bundled gambling blocklist is applied by the filter VPN. */
    var gamblingFilter: Boolean
        get() = prefs.getBoolean(KEY_GAMBLING_FILTER, true)
        set(value) = prefs.edit().putBoolean(KEY_GAMBLING_FILTER, value).apply()

    /** True when Google, Bing, YouTube and DuckDuckGo are forced to safe search. */
    var safeSearch: Boolean
        get() = prefs.getBoolean(KEY_SAFE_SEARCH, true)
        set(value) = prefs.edit().putBoolean(KEY_SAFE_SEARCH, value).apply()

    /** Skin masking is not supported on Android. Kept false for compatibility. */
    var skinMask: Boolean
        get() = false
        set(value) = prefs.edit().putBoolean(KEY_SKIN_MASK, false).apply()

    /** True while the user wants the App lock service on. Survives updates. */
    var appLockServiceWanted: Boolean
        get() = prefs.getBoolean(KEY_APP_LOCK_WANTED, false)
        set(value) = prefs.edit().putBoolean(KEY_APP_LOCK_WANTED, value).apply()

    /** True when a parent phone locked settings on this phone. */
    var parentOnly: Boolean
        get() = prefs.getBoolean(KEY_PARENT_ONLY, false)
        set(value) = prefs.edit().putBoolean(KEY_PARENT_ONLY, value).apply()

    /** True once the setup wizard has been finished, so it opens only once. */
    var onboardingDone: Boolean
        get() = prefs.getBoolean(KEY_ONBOARDING_DONE, false)
        set(value) = prefs.edit().putBoolean(KEY_ONBOARDING_DONE, value).apply()
}
