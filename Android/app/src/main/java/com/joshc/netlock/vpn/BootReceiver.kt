package com.joshc.netlock.vpn

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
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
}
