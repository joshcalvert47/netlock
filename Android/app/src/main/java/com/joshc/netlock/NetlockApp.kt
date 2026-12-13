package com.joshc.netlock

import android.app.Application
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Sites
import com.joshc.netlock.vpn.FilterState

class NetlockApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Prefs.init(this)
        Sites.init(this)
        FilterState.init(this)
    }
}
