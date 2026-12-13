package com.joshc.netlock.vm

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Sites
import com.joshc.netlock.vpn.FilterState
import com.joshc.netlock.vpn.FilterVpnService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainViewModel(app: Application) : AndroidViewModel(app) {

    data class UiState(
        val running: Boolean = false,
        val wanted: Boolean = false,
        val paused: Boolean = false,
        val revoked: Boolean = false,
        val sites: List<String> = emptyList(),
        val queries: Long = 0,
        val blocked: Long = 0,
        val canary: Canary.Result = Canary.Result.UNKNOWN,
        val canaryCheckedAt: Long = 0,
        val message: String? = null
    )

    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state

    init {
        viewModelScope.launch {
            FilterState.running.collect { running ->
                _state.update { it.copy(running = running) }
                if (running) runCanary()
            }
        }
        viewModelScope.launch {
            FilterState.revoked.collect { revoked -> _state.update { it.copy(revoked = revoked) } }
        }
        viewModelScope.launch {
            FilterState.queries.collect { queries -> _state.update { it.copy(queries = queries) } }
        }
        viewModelScope.launch {
            FilterState.blocked.collect { blocked -> _state.update { it.copy(blocked = blocked) } }
        }
        viewModelScope.launch {
            Sites.flow.collect { sites -> _state.update { it.copy(sites = sites) } }
        }
        refreshFlags()
    }

    /** Called when the app comes back to the foreground. */
    fun refresh() {
        refreshFlags()
        if (_state.value.running) runCanary()
    }

    fun startService() {
        FilterVpnService.start(getApplication())
        FilterState.setRevoked(false)
        Prefs.revoked = false
        refreshFlags()
    }

    fun pause() {
        FilterVpnService.pause(getApplication())
        Prefs.paused = true
        Prefs.wanted = true
        refreshFlags()
    }

    fun resume() {
        Prefs.paused = false
        startService()
    }

    fun stop() {
        FilterVpnService.stop(getApplication())
        Prefs.wanted = false
        Prefs.paused = false
        refreshFlags()
    }

    fun addSite(raw: String) {
        if (!Sites.add(raw)) {
            _state.update {
                it.copy(message = "Use a domain name, and no more than ${Sites.MAX} sites.")
            }
        }
    }

    fun removeSite(site: String) {
        Sites.remove(site)
    }

    fun dismissMessage() {
        _state.update { it.copy(message = null) }
    }

    fun runCanary() {
        if (!_state.value.running) {
            _state.update { it.copy(canary = Canary.Result.UNKNOWN) }
            return
        }
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) { Canary.run() }
            _state.update {
                it.copy(canary = result, canaryCheckedAt = System.currentTimeMillis())
            }
        }
    }

    private fun refreshFlags() {
        _state.update {
            it.copy(
                wanted = Prefs.wanted,
                paused = Prefs.paused,
                revoked = Prefs.revoked
            )
        }
    }
}
