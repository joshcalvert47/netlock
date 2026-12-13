package com.joshc.netlock

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.ContextCompat
import com.joshc.netlock.ui.NetlockApp
import com.joshc.netlock.vm.MainViewModel

class MainActivity : ComponentActivity() {

    private val model: MainViewModel by viewModels()

    private val consent = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        if (result.resultCode == Activity.RESULT_OK) model.startService()
    }

    private val notifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notifications.launch(Manifest.permission.POST_NOTIFICATIONS)
        }

        setContent {
            NetlockApp(
                model = model,
                onTurnOn = ::turnOn,
                onResume = { model.resume() },
                onPause = { model.pause() },
                onTurnOff = { model.stop() }
            )
        }
    }

    override fun onResume() {
        super.onResume()
        model.refresh()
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
