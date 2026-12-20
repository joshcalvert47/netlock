package com.joshc.netlock.parent

import android.content.Context
import android.content.Intent
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Receives Firebase Cloud Messaging pushes from the family Worker. The token is
 * sent to the server with the parent token; a message shows a notification and
 * asks the open app to refresh.
 */
class ParentPushService : FirebaseMessagingService() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onNewToken(token: String) {
        val prefs = getSharedPreferences("netlock_parent", Context.MODE_PRIVATE)
        prefs.edit().putString("fcm_token", token).putBoolean("pushRegistered", false).apply()
        val parentToken = prefs.getString("token", null) ?: return
        scope.launch {
            try {
                ParentAPI.configure(getString(R.string.family_server_url))
                ParentAPI.registerPush(parentToken, token)
                prefs.edit().putString("registeredPush", token).putBoolean("pushRegistered", true).apply()
            } catch (_: Exception) {
                // The next refresh registers the token again.
            }
        }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        val title = message.notification?.title
            ?: data["title"]
            ?: "Netlock Parent"
        val body = message.notification?.body
            ?: data["body"]
            ?: "Open Netlock Parent to see what changed."
        val childId = data["childId"]
        val eventId = data["eventId"]
        val kind = data["kind"]
        // In the foreground the system does not show the notification itself.
        if (message.notification != null || data.isNotEmpty()) {
            ParentNotifier.post(applicationContext, title, body, childId, eventId, kind)
        }
        sendBroadcast(
            Intent(ACTION_REFRESH).setPackage(packageName)
        )
    }

    companion object {
        const val ACTION_REFRESH = "com.joshc.netlock.parent.REFRESH"
    }
}
