package com.joshc.netlock.family

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.joshc.netlock.MainActivity
import com.joshc.netlock.R

/**
 * Receives push messages from the family Worker (through FCM).
 *
 * A push is only a hint: it asks the phone to sync now and shows a short
 * notification. The filter never depends on push; when push is off (no
 * google-services.json, or the user turned notifications off) the app keeps
 * working by polling.
 */
class NetlockPushService : FirebaseMessagingService() {

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        FamilyLink.registerPushToken(applicationContext, token)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        val ctx = applicationContext
        val mode = ctx.getSharedPreferences("netlock_unified", Context.MODE_PRIVATE)
            .getString("mode", null)
        if (mode == "parent") {
            // Parent alerts: refresh the parent model and show one notification.
            ctx.sendBroadcast(
                Intent("com.joshc.netlock.parent.REFRESH").setPackage(ctx.packageName)
            )
            // A notification payload is already shown by Android itself.
            if (message.notification != null) return
            val data = message.data
            if (!com.joshc.netlock.parent.ParentAlertFiltersStore.allows(ctx, data["kind"])) return
            val title = data["title"] ?: "Netlock Parent"
            val body = data["body"] ?: "Child phone activity"
            com.joshc.netlock.parent.ParentNotifier.post(
                ctx,
                title,
                body,
                data["childId"],
                data["eventId"],
                data["kind"]
            )
            return
        }
        FamilyLink.tick(ctx, force = true)

        // A message with a notification payload is already shown by Android
        // while the app is in the background. Posting it again here would show
        // two notifications for one push, so only post data-only messages.
        if (message.notification != null) return

        val title = message.data["title"]
            ?: getString(R.string.family_push_title)
        val body = message.data["body"]
            ?: getString(R.string.family_push_body)
        post(ctx, title, body)
    }

    companion object {
        const val CHANNEL = "family_link"

        /** Creates the channel once. Safe to call on every app start. */
        fun createChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL) != null) return
            val channel = NotificationChannel(
                CHANNEL,
                "Family link",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Messages from the family link, like a site that was allowed or new settings."
            }
            manager.createNotificationChannel(channel)
        }

        private fun post(context: Context, title: String, body: String) {
            createChannel(context)
            val manager = NotificationManagerCompat.from(context)
            if (!manager.areNotificationsEnabled()) return
            val open = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                0,
                open,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val notification = NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setContentIntent(pending)
                .build()
            try {
                manager.notify((System.currentTimeMillis() % Int.MAX_VALUE).toInt(), notification)
            } catch (error: SecurityException) {
                // Notification permission was turned off; the in-app sheet still shows the state.
            }
        }
    }
}
