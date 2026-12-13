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
        FilterVpnService.start(context)
    }
}
