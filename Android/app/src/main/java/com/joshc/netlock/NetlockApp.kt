package com.joshc.netlock

import android.app.Application
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Sites
import com.joshc.netlock.vpn.FilterState

class NetlockApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Prefs.init(this)
        Sites.init(this)
        Keywords.init(this)
        PinStore.init(this)
        EventLog.init(this)
        Schedule.init(this)
        AdminManager.init(this)
        FilterState.init(this)
    }
}
