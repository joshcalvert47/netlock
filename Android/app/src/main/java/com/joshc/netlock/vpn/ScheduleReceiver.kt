package com.joshc.netlock.vpn

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule

/**
 * Runs when quiet hours open or close. It only resumes a pause that the schedule
 * itself made, so a parent's tailnet pause is never undone.
 */
class ScheduleReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_TICK = "com.joshc.netlock.SCHEDULE"
        const val ACTION_RECONNECT = "com.joshc.netlock.RECONNECT"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == ACTION_RECONNECT) {
            if (Prefs.wanted && !Prefs.paused) {
                EventLog.log("filter", "Reconnecting after another VPN")
                FilterVpnService.start(context)
            }
            com.joshc.netlock.widget.NetlockWidget.update(context)
            Schedule.arm(context)
            return
        }

        val quiet = Schedule.inQuietWindow(System.currentTimeMillis())

        if (quiet) {
            Prefs.scheduled = true
            EventLog.log("schedule", "Quiet hours began")
            FilterVpnService.pause(context)
        } else if (Prefs.scheduled) {
            Prefs.scheduled = false
            EventLog.log("schedule", "Quiet hours ended")
            if (!Prefs.paused) FilterVpnService.start(context)
        }

        com.joshc.netlock.widget.NetlockWidget.update(context)
        Schedule.arm(context)
    }
}
