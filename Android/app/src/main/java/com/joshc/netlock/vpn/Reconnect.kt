package com.joshc.netlock.vpn

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import com.joshc.netlock.data.Prefs

/**
 * Another VPN has the one VPN slot. When Allow other VPNs is on, Netlock lets
 * it run for one hour; when off, it tries to take the slot back at once. If
 * the other VPN still holds it, it tries again a little later.
 */
object Reconnect {
    const val HOUR_MS = 60 * 60 * 1000L
    const val RETRY_MS = 15 * 60 * 1000L
    const val QUICK_MS = 15 * 1000L
    private const val REQUEST_CODE = 42

    fun scheduleIn(context: Context, delayMs: Long) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        val at = System.currentTimeMillis() + delayMs
        Prefs.reconnectAt = at
        val pending = pendingIntent(context)
        manager.cancel(pending)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !manager.canScheduleExactAlarms()) {
            // A few minutes late is fine for a reconnect.
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        } else {
            manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
        }
    }

    fun cancel(context: Context) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        manager.cancel(pendingIntent(context))
        Prefs.reconnectAt = 0L
    }

    private fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, ScheduleReceiver::class.java).setAction(ScheduleReceiver.ACTION_RECONNECT),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )
}
