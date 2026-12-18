package com.joshc.netlock.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.joshc.netlock.MainActivity
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule

/**
 * The platform's version of the iOS on-demand rule: put the filter back after a
 * reboot or an app update, but never after a deliberate pause.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        // Alarms do not survive a reboot, so quiet hours are re-armed here.
        Schedule.arm(context)
        if (intent?.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            notifyIfAppLockOff(context)
        }
        if (!Prefs.wanted || Prefs.paused) return
        // If another VPN still has its hour, wait for the alarm instead of
        // starting right away.
        val remaining = Prefs.reconnectAt - System.currentTimeMillis()
        if (Prefs.revoked && remaining > 0) {
            Reconnect.scheduleIn(context, remaining)
            return
        }
        FilterVpnService.start(context)
    }

    /** Android turns off accessibility services on some updates. Tell the user. */
    private fun notifyIfAppLockOff(context: Context) {
        if (!Prefs.appLockServiceWanted) return
        if (AdminManager.isOwner) return
        if (AdminManager.isAppLockServiceOn()) return

        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = "applock"
        if (manager.getNotificationChannel(channel) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    channel,
                    context.getString(R.string.app_lock_channel),
                    NotificationManager.IMPORTANCE_HIGH
                )
            )
        }
        val open = PendingIntent.getActivity(
            context,
            3,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = Notification.Builder(context, channel)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentTitle(context.getString(R.string.app_lock_notify_title))
            .setContentText(context.getString(R.string.app_lock_notify_text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(3, notification)
        } catch (error: SecurityException) {
            // Notifications are blocked; the in-app prompt still shows.
        }
    }
}
