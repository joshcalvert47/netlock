package com.joshc.netlock

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.enableEdgeToEdge
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.ContextCompat
import com.joshc.netlock.parent.ParentModel
import com.joshc.netlock.parent.ParentNotifier
import com.joshc.netlock.ui.UnifiedApp
import com.joshc.netlock.vm.MainViewModel

class MainActivity : ComponentActivity() {

    private val model: MainViewModel by viewModels()
    private val parentModel: ParentModel by viewModels()

    private val consent = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        if (result.resultCode == Activity.RESULT_OK) model.startService()
    }

    private val notifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    private val parentRefreshReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            parentModel.refresh(silent = true)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        ParentNotifier.createChannel(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notifications.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        ContextCompat.registerReceiver(
            this,
            parentRefreshReceiver,
            IntentFilter("com.joshc.netlock.parent.REFRESH"),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        handleNotificationTap(intent)

        setContent {
            UnifiedApp(
                childModel = model,
                parentModel = parentModel,
                onTurnOn = ::turnOn,
                onResume = { model.resume() }
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleNotificationTap(intent)
    }

    override fun onResume() {
        super.onResume()
        model.refresh()
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(parentRefreshReceiver)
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
            parentModel.onNotificationTap(childId, eventId, kind)
        }
    }

    /**
     * Android asks consent once per VPN configuration. After that the service can
     * be started from the app, the notification or the boot receiver.
     */
    private fun turnOn() {
        val request: Intent? = VpnService.prepare(this)
        if (request != null) {
            consent.launch(request)
        } else {
            model.startService()
        }
    }
}
