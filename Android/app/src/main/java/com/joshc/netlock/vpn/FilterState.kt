package com.joshc.netlock.vpn

import android.content.Context
import com.joshc.netlock.data.Prefs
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
    }

    fun setRevoked(value: Boolean) {
        _revoked.value = value
        context?.let { Prefs.revoked = value }
    }

    fun countQuery(blockedByFilter: Boolean) {
        _queries.value += 1
        if (blockedByFilter) _blocked.value += 1
    }

    /** Called by the service when the platform tears the tunnel down. */
    fun reset() {
        _running.value = false
        _queries.value = 0
        _blocked.value = 0
    }
}
