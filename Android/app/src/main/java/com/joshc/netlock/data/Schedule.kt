package com.joshc.netlock.data

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import com.joshc.netlock.vpn.ScheduleReceiver
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * Quiet hours: a window each day when the filter pauses by itself. Times are
 * minutes from midnight, and a window may run past midnight (21:00 to 07:00).
 */
object Schedule {
    private const val KEY_ON = "scheduleOn"
    private const val KEY_START = "scheduleStart"
    private const val KEY_END = "scheduleEnd"

    private lateinit var prefs: SharedPreferences

    fun init(context: Context) {
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
    }

    var enabled: Boolean
        get() = prefs.getBoolean(KEY_ON, false)
        set(value) = prefs.edit().putBoolean(KEY_ON, value).apply()

    /** Minutes from midnight, 0 to 1439. Default 21:00. */
    var startMinute: Int
        get() = prefs.getInt(KEY_START, 21 * 60)
        set(value) = prefs.edit().putInt(KEY_START, value.coerceIn(0, 1439)).apply()

    /** Minutes from midnight, 0 to 1439. Default 07:00. */
    var endMinute: Int
        get() = prefs.getInt(KEY_END, 7 * 60)
        set(value) = prefs.edit().putInt(KEY_END, value.coerceIn(0, 1439)).apply()

    /** True during the quiet window, including a window that crosses midnight. */
    fun inQuietWindow(now: Long): Boolean = inQuietWindow(startMinute, endMinute, enabled, now)

    /** The next moment the window opens or closes, or null when the schedule is off. */
    fun nextTransition(now: Long): Long? = nextTransition(startMinute, endMinute, enabled, now)

    /** The same two rules, without the stored settings, so they can be tested. */
    fun inQuietWindow(start: Int, end: Int, enabled: Boolean, now: Long): Boolean {
        if (!enabled || start == end) return false
        val minute = minuteOfDay(now)
        return if (start < end) {
            minute >= start && minute < end
        } else {
            minute >= start || minute < end
        }
    }

    fun nextTransition(start: Int, end: Int, enabled: Boolean, now: Long): Long? {
        if (!enabled || start == end) return null
        val zone = ZoneId.systemDefault()
        val current = Instant.ofEpochMilli(now).atZone(zone)
        var best: ZonedDateTime? = null
        for (minute in intArrayOf(start, end)) {
            var next = current.toLocalDate()
                .atTime(LocalTime.of(minute / 60, minute % 60))
                .atZone(zone)
            if (!next.isAfter(current)) next = next.plusDays(1)
            if (best == null || next.isBefore(best)) best = next
        }
        return best?.toInstant()?.toEpochMilli()
    }

    /** Sets (or cancels) the alarm for the next open or close. */
    fun arm(context: Context) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        val pending = pendingIntent(context)
        manager.cancel(pending)

        val at = nextTransition(System.currentTimeMillis()) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !manager.canScheduleExactAlarms()) {
            // Without the exact-alarm grant the switch can land a little late,
            // which is fine for a quiet window.
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        } else {
            manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }

    private fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        0,
        Intent(context, ScheduleReceiver::class.java).setAction(ScheduleReceiver.ACTION_TICK),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    private fun minuteOfDay(now: Long): Int {
        val time = Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).toLocalTime()
        return time.hour * 60 + time.minute
    }

    /** "21:00", for the screen. */
    fun label(minute: Int): String =
        String.format(java.util.Locale.US, "%02d:%02d", minute / 60, minute % 60)
}
