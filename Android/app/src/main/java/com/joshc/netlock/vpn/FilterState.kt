package com.joshc.netlock.vpn

import android.content.Context
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Stats
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * The service and the UI run in different places, so the few facts the screens
 * need live here. Counters are read every second by the UI, nothing is stored.
 */
object FilterState {
    private val _running = MutableStateFlow(false)
    val running: StateFlow<Boolean> = _running

    private val _revoked = MutableStateFlow(false)
    val revoked: StateFlow<Boolean> = _revoked

    private val _queries = MutableStateFlow(0L)
    val queries: StateFlow<Long> = _queries

    private val _blocked = MutableStateFlow(0L)
    val blocked: StateFlow<Long> = _blocked

    private var context: Context? = null

    fun init(context: Context) {
        this.context = context.applicationContext
        _revoked.value = Prefs.revoked
    }

    fun setRunning(value: Boolean) {
        _running.value = value
        context?.let { com.joshc.netlock.widget.NetlockWidget.update(it) }
    }

    fun setRevoked(value: Boolean) {
        _revoked.value = value
        context?.let {
            Prefs.revoked = value
            com.joshc.netlock.widget.NetlockWidget.update(it)
        }
    }

    fun countQuery(blockedByFilter: Boolean, host: String? = null) {
        _queries.value += 1
        if (blockedByFilter) _blocked.value += 1
        Stats.record(blockedByFilter, host)
    }

    /** A clean lookup whose answer pointed at a blocked host through a CNAME. */
    fun countCnameBlock(host: String? = null) {
        _blocked.value += 1
        Stats.recordCnameBlock(host)
    }

    /** Called by the service when the platform tears the tunnel down. */
    fun reset() {
        _running.value = false
        _queries.value = 0
        _blocked.value = 0
        Stats.flush()
    }
}
