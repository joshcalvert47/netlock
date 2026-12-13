package com.joshc.netlock.vm

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.PinStore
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

    enum class PinMode { VERIFY, CREATE }

    /** What runs when the PIN is accepted. */
    sealed interface After {
        data object Stop : After
        data object Pause : After
        data object RemovePin : After
        data object ChangePin : After
        data class RemoveSite(val site: String) : After
    }

    data class PinDialog(
        val mode: PinMode,
        val title: String,
        val after: After? = null,
        val error: String? = null,
        val lockedUntil: Long = 0
    )

    data class UiState(
        val running: Boolean = false,
        val wanted: Boolean = false,
        val paused: Boolean = false,
        val revoked: Boolean = false,
        val pinSet: Boolean = false,
        val pinDialog: PinDialog? = null,
        val sites: List<String> = emptyList(),
        val events: List<EventLog.Event> = emptyList(),
        val queries: Long = 0,
        val blocked: Long = 0,
        val canary: Canary.Result = Canary.Result.UNKNOWN,
        val canaryCheckedAt: Long = 0,
        val message: String? = null
    )

    private val _state = MutableStateFlow(UiState(pinSet = PinStore.isSet))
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
        viewModelScope.launch {
            EventLog.flow.collect { events -> _state.update { it.copy(events = events) } }
        }
        refreshFlags()
    }

    /** Called when the app comes back to the foreground. */
    fun refresh() {
        refreshFlags()
        _state.update { it.copy(pinSet = PinStore.isSet) }
        if (_state.value.running) runCanary()
    }

    // MARK: - Filter

    fun startService() {
        FilterVpnService.start(getApplication())
        FilterState.setRevoked(false)
        Prefs.revoked = false
        refreshFlags()
    }

    fun resume() {
        Prefs.paused = false
        startService()
    }

    /** A PIN is needed when one is set, so a child cannot switch the filter off. */
    fun requestStop() {
        requirePin(After.Stop, "Enter your parent PIN to turn the filter off.") { stopNow() }
    }

    fun requestPause() {
        requirePin(After.Pause, "Enter your parent PIN to pause the filter.") { pauseNow() }
    }

    private fun stopNow() {
        FilterVpnService.stop(getApplication())
        Prefs.wanted = false
        Prefs.paused = false
        refreshFlags()
    }

    private fun pauseNow() {
        FilterVpnService.pause(getApplication())
        Prefs.paused = true
        Prefs.wanted = true
        refreshFlags()
    }

    // MARK: - Sites

    fun addSite(raw: String) {
        if (Sites.add(raw)) {
            EventLog.log("site", "Blocked ${raw.trim().lowercase()}")
        } else {
            _state.update {
                it.copy(message = "Use a domain name, and no more than ${Sites.MAX} sites.")
            }
        }
    }

    fun requestRemoveSite(site: String) {
        requirePin(After.RemoveSite(site), "Enter your parent PIN to remove $site.") {
            Sites.remove(site)
            EventLog.log("site", "Removed $site")
        }
    }

    // MARK: - PIN

    fun setPin() {
        if (PinStore.isSet) {
            changePin()
            return
        }
        _state.update {
            it.copy(pinDialog = PinDialog(PinMode.CREATE, "Choose a PIN from 4 to 8 digits."))
        }
    }

    fun changePin() {
        if (!PinStore.isSet) {
            setPin()
            return
        }
        _state.update {
            it.copy(
                pinDialog = PinDialog(
                    mode = PinMode.VERIFY,
                    title = "Enter your parent PIN to change it.",
                    after = After.ChangePin
                )
            )
        }
    }

    fun removePin() {
        if (!PinStore.isSet) return
        _state.update {
            it.copy(
                pinDialog = PinDialog(
                    mode = PinMode.VERIFY,
                    title = "Enter your parent PIN to remove it.",
                    after = After.RemovePin
                )
            )
        }
    }

    fun dismissPin() {
        _state.update { it.copy(pinDialog = null) }
    }

    fun submitPin(pin: String) {
        val dialog = _state.value.pinDialog ?: return

        when (dialog.mode) {
            PinMode.CREATE -> {
                if (!PinStore.valid(pin)) {
                    updateDialog { it.copy(error = "Use 4 to 8 digits.") }
                    return
                }
                if (!PinStore.save(pin)) {
                    updateDialog { it.copy(error = "Could not save the PIN.") }
                    return
                }
                EventLog.log("pin", "Parent PIN set")
                _state.update { it.copy(pinDialog = null, pinSet = true) }
            }

            PinMode.VERIFY -> {
                if (PinStore.isLockedOut) {
                    lockDialog()
                    return
                }
                if (!PinStore.verify(pin)) {
                    EventLog.log("pin", "Wrong parent PIN")
                    if (PinStore.isLockedOut) {
                        lockDialog()
                    } else {
                        updateDialog { it.copy(error = "Incorrect PIN.") }
                    }
                    return
                }

                val after = dialog.after
                _state.update { it.copy(pinDialog = null, pinSet = PinStore.isSet) }
                if (after != null) execute(after)
            }
        }
    }

    private fun requirePin(after: After, title: String, run: () -> Unit) {
        if (!PinStore.isSet) {
            run()
            return
        }
        _state.update {
            it.copy(pinDialog = PinDialog(mode = PinMode.VERIFY, title = title, after = after))
        }
    }

    private fun execute(after: After) {
        when (after) {
            After.Stop -> stopNow()
            After.Pause -> pauseNow()
            After.RemovePin -> {
                PinStore.remove()
                EventLog.log("pin", "Parent PIN removed")
                _state.update { it.copy(pinSet = false) }
            }
            After.ChangePin -> {
                _state.update {
                    it.copy(
                        pinDialog = PinDialog(
                            mode = PinMode.CREATE,
                            title = "Choose a new PIN from 4 to 8 digits."
                        )
                    )
                }
            }
            is After.RemoveSite -> {
                Sites.remove(after.site)
                EventLog.log("site", "Removed ${after.site}")
            }
        }
    }

    private fun updateDialog(change: (PinDialog) -> PinDialog) {
        _state.update { state ->
            state.copy(pinDialog = state.pinDialog?.let(change))
        }
    }

    private fun lockDialog() {
        val remaining = PinStore.remainingMillis()
        updateDialog {
            it.copy(
                error = lockoutMessage(remaining),
                lockedUntil = System.currentTimeMillis() + remaining
            )
        }
    }

    fun clearLog() {
        EventLog.clear()
    }

    fun dismissMessage() {
        _state.update { it.copy(message = null) }
    }

    // MARK: - Canary

    fun runCanary() {
        if (!_state.value.running) {
            _state.update { it.copy(canary = Canary.Result.UNKNOWN) }
            return
        }
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) { Canary.run() }
            val previous = _state.value.canary
            _state.update {
                it.copy(canary = result, canaryCheckedAt = System.currentTimeMillis())
            }
            if (result == Canary.Result.LEAKING && previous != Canary.Result.LEAKING) {
                EventLog.log("canary", "Test sites resolved normally")
            }
        }
    }

    private fun refreshFlags() {
        _state.update {
            it.copy(
                wanted = Prefs.wanted,
                paused = Prefs.paused,
                revoked = Prefs.revoked,
                pinSet = PinStore.isSet
            )
        }
    }

    private fun lockoutMessage(millis: Long): String {
        val seconds = ((millis + 999) / 1000).coerceAtLeast(1)
        if (seconds < 60) {
            return "Too many attempts. Try again in $seconds seconds."
        }
        val minutes = (seconds + 59) / 60
        return "Too many attempts. Try again in $minutes minute${if (minutes == 1L) "" else "s"}."
    }
}
