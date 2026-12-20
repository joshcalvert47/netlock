package com.joshc.netlock

import android.app.Application
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.data.Allowlist
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Sites
import com.joshc.netlock.data.Stats
import com.joshc.netlock.family.FamilyLink
import com.joshc.netlock.family.NetlockPushService
import com.joshc.netlock.vpn.FilterState

class NetlockApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Prefs.init(this)
        Sites.init(this)
        Allowlist.init(this)
        Keywords.init(this)
        PinStore.init(this)
        EventLog.init(this)
        Stats.init(this)
        Schedule.init(this)
        AppRules.init(this)
        AdminManager.init(this)
        FilterState.init(this)
        FamilyLink.init(this)
        NetlockPushService.createChannel(this)
    }
}
