package com.joshc.netlock.parent

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.joshc.netlock.MainActivity
import com.joshc.netlock.R

/** Notifications for child alerts: local events and remote push from the Worker. */
object ParentNotifier {
    const val CHANNEL = "child_alerts"

    fun createChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL) != null) return
        val channel = NotificationChannel(
            CHANNEL,
            "Child alerts",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Alerts when a child phone changes a setting, asks for a site, enters a wrong PIN, or loses protection."
        }
        manager.createNotificationChannel(channel)
    }

    fun post(
        context: Context,
        title: String,
        body: String,
        childId: String? = null,
        eventId: String? = null,
        kind: String? = null
    ) {
        if (!ParentAlertFiltersStore.allows(context, kind)) return
        createChannel(context)
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        val intent = Intent(context, com.joshc.netlock.MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (childId != null) putExtra("childId", childId)
            if (eventId != null) putExtra("eventId", eventId)
            if (kind != null) putExtra("kind", kind)
        }
        val pending = PendingIntent.getActivity(
            context,
            (System.currentTimeMillis() % Int.MAX_VALUE).toInt(),
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(pending)
            .build()
        try {
            manager.notify((System.currentTimeMillis() % Int.MAX_VALUE).toInt(), notification)
        } catch (_: SecurityException) {
            // Permission was revoked; the alert list still shows the event.
        }
    }
}
