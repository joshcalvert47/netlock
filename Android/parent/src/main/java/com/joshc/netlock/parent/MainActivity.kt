package com.joshc.netlock.parent

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.ContextCompat

class MainActivity : ComponentActivity() {
    private val model: ParentModel by viewModels()
    private val notificationPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    private val refreshReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            model.refresh(silent = true)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        ParentNotifier.createChannel(this)
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        ContextCompat.registerReceiver(
            this,
            refreshReceiver,
            IntentFilter(ParentPushService.ACTION_REFRESH),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        handleNotificationTap(intent)
        setContent {
            ParentApp(model)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleNotificationTap(intent)
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(refreshReceiver)
        } catch (_: Exception) {
            // Already unregistered.
        }
        super.onDestroy()
    }

    private fun handleNotificationTap(intent: Intent?) {
        val childId = intent?.getStringExtra("childId")
        val eventId = intent?.getStringExtra("eventId")
        val kind = intent?.getStringExtra("kind")
        if (childId != null || eventId != null) {
            model.onNotificationTap(childId, eventId, kind)
        }
    }
}
