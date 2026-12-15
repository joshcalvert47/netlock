package com.joshc.netlock.vm

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Sites
import com.joshc.netlock.data.Totp
import com.joshc.netlock.vpn.FilterState
import com.joshc.netlock.vpn.FilterVpnService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainViewModel(app: Application) : AndroidViewModel(app) {

    enum class PinMode { VERIFY, CREATE, RECOVER }

    /** What runs when the PIN is accepted. */
    sealed interface After {
        data object Stop : After
        data object Pause : After
        data object RemovePin : After
        data object ChangePin : After
        data class RemoveSite(val site: String) : After
        data class RemoveKeyword(val keyword: String) : After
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
        val recoverySet: Boolean = false,
        val recoverySecret: String? = null,
        val sites: List<String> = emptyList(),
        val keywords: List<String> = emptyList(),
        val events: List<EventLog.Event> = emptyList(),
        val queries: Long = 0,
        val blocked: Long = 0,
        val canary: Canary.Result = Canary.Result.UNKNOWN,
        val canaryCheckedAt: Long = 0,
        val message: String? = null,
        val scheduleOn: Boolean = false,
        val scheduleStart: Int = 21 * 60,
        val scheduleEnd: Int = 7 * 60,
        val owner: Boolean = false,
        val managedApps: List<AdminManager.ManagedApp> = emptyList(),
        val lockedApps: List<String> = emptyList(),
        val uninstallBlocked: Boolean = false,
        val alwaysOn: Boolean = false
    )

    private val _state = MutableStateFlow(
        UiState(
            pinSet = PinStore.isSet,
            keywords = Keywords.current(),
            recoverySet = PinStore.hasRecovery,
            scheduleOn = Schedule.enabled,
            scheduleStart = Schedule.startMinute,
            scheduleEnd = Schedule.endMinute
        )
    )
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
            Keywords.flow.collect { keywords -> _state.update { it.copy(keywords = keywords) } }
        }
        viewModelScope.launch {
            EventLog.flow.collect { events -> _state.update { it.copy(events = events) } }
        }
        refreshFlags()
        refreshManaged()
    }

    /** Called when the app comes back to the foreground. */
    fun refresh() {
        refreshFlags()
        refreshManaged()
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
        Prefs.scheduled = false
        startService()
    }

    /** A PIN is needed when one is set, so a child cannot switch the filter off. */
    fun requestStop() {
        requirePin(After.Stop, text(R.string.pin_stop_title)) { stopNow() }
    }

    fun requestPause() {
        requirePin(After.Pause, text(R.string.pin_pause_title)) { pauseNow() }
    }

    private fun stopNow() {
        FilterVpnService.stop(getApplication())
        Prefs.wanted = false
        Prefs.paused = false
        Prefs.scheduled = false
        refreshFlags()
    }

    private fun pauseNow() {
        FilterVpnService.pause(getApplication())
        Prefs.paused = true
        Prefs.wanted = true
        Prefs.scheduled = false
        refreshFlags()
    }

    // MARK: - Sites

    fun addSite(raw: String) {
        if (Sites.add(raw)) {
            EventLog.log("site", "Blocked ${raw.trim().lowercase()}")
        } else {
            _state.update {
                it.copy(message = text(R.string.site_error, Sites.MAX))
            }
        }
    }

    fun requestRemoveSite(site: String) {
        requirePin(After.RemoveSite(site), text(R.string.pin_remove_site_title, site)) {
            Sites.remove(site)
            EventLog.log("site", "Removed $site")
        }
    }

    // MARK: - Keywords

    /** The built-in words are always on; this only ever adds to them. */
    fun addKeyword(raw: String) {
        val word = Keywords.normalize(raw)
        if (word == null || !Keywords.add(word)) {
            _state.update { it.copy(message = text(R.string.keyword_error, Keywords.MAX)) }
            return
        }
        EventLog.log("keyword", "Blocked keyword $word")
    }

    fun requestRemoveKeyword(keyword: String) {
        requirePin(After.RemoveKeyword(keyword), text(R.string.pin_remove_keyword_title, keyword)) {
            Keywords.remove(keyword)
            EventLog.log("keyword", "Removed keyword $keyword")
        }
    }

    // MARK: - Quiet hours

    fun setScheduleEnabled(enabled: Boolean) {
        Schedule.enabled = enabled
        Schedule.arm(getApplication())
        EventLog.log(
            "schedule",
            if (enabled) {
                "Quiet hours set ${Schedule.label(Schedule.startMinute)} to ${Schedule.label(Schedule.endMinute)}"
            } else {
                "Quiet hours off"
            }
        )
        _state.update { it.copy(scheduleOn = enabled) }
    }

    fun setScheduleStart(minute: Int) {
        Schedule.startMinute = minute
        Schedule.arm(getApplication())
        _state.update { it.copy(scheduleStart = Schedule.startMinute) }
    }

    fun setScheduleEnd(minute: Int) {
        Schedule.endMinute = minute
        Schedule.arm(getApplication())
        _state.update { it.copy(scheduleEnd = Schedule.endMinute) }
    }

    // MARK: - Managed mode

    fun refreshManaged() {
        if (!AdminManager.isOwner) {
            _state.update { it.copy(owner = false) }
            return
        }
        _state.update {
            it.copy(
                owner = true,
                managedApps = AdminManager.launchableApps(),
                lockedApps = AdminManager.lockedApps(),
                uninstallBlocked = AdminManager.isUninstallBlocked(),
                alwaysOn = AdminManager.isAlwaysOn()
            )
        }
    }

    fun toggleLockedApp(packageName: String) {
        val current = _state.value.lockedApps
        val next = if (packageName in current) current - packageName else current + packageName
        AdminManager.lockApps(next)
        EventLog.log(
            "admin",
            if (packageName in next) "Locked $packageName" else "Unlocked $packageName"
        )
        _state.update { it.copy(lockedApps = next) }
    }

    fun setUninstallBlocked(blocked: Boolean) {
        AdminManager.setUninstallBlocked(blocked)
        EventLog.log("admin", if (blocked) "Uninstall blocked" else "Uninstall allowed")
        _state.update { it.copy(uninstallBlocked = blocked) }
    }

    fun setAlwaysOn(enabled: Boolean) {
        AdminManager.setAlwaysOn(enabled)
        EventLog.log("admin", if (enabled) "Always-on VPN on" else "Always-on VPN off")
        _state.update { it.copy(alwaysOn = enabled) }
    }

    fun lockNow() {
        AdminManager.lockPhoneNow()
        EventLog.log("admin", "Screen locked")
    }

    // MARK: - PIN

    fun setPin() {
        if (PinStore.isSet) {
            changePin()
            return
        }
        _state.update {
            it.copy(pinDialog = PinDialog(PinMode.CREATE, text(R.string.pin_create_title)))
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
                    title = text(R.string.pin_change_title),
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
                    title = text(R.string.pin_remove_title),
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
                    updateDialog { it.copy(error = text(R.string.pin_error_length)) }
                    return
                }
                if (!PinStore.save(pin)) {
                    updateDialog { it.copy(error = text(R.string.pin_error_save)) }
                    return
                }
                EventLog.log("pin", "Parent PIN set")
                _state.update { it.copy(pinDialog = null, pinSet = true) }
            }

            PinMode.VERIFY -> {
                if (PinStore.isLockedOut) {
                    lockDialog(PinStore.remainingMillis())
                    return
                }
                if (!PinStore.verify(pin)) {
                    EventLog.log("pin", "Wrong parent PIN")
                    if (PinStore.isLockedOut) {
                        lockDialog(PinStore.remainingMillis())
                    } else {
                        updateDialog { it.copy(error = text(R.string.pin_error_wrong)) }
                    }
                    return
                }

                val after = dialog.after
                _state.update { it.copy(pinDialog = null, pinSet = PinStore.isSet) }
                if (after != null) execute(after)
            }

            PinMode.RECOVER -> {
                // Codes are submitted by submitRecovery, not here.
                return
            }
        }
    }

    // MARK: - Authenticator recovery

    /** Creates a secret and shows it once, so the parent can add it to an app. */
    fun enableRecovery() {
        if (!PinStore.isSet) {
            _state.update { it.copy(message = text(R.string.pin_set_first)) }
            return
        }
        val secret = Totp.newSecret()
        PinStore.enableRecovery(secret)
        EventLog.log("pin", "Authenticator recovery set up")
        _state.update { it.copy(recoverySet = true, recoverySecret = secret) }
    }

    fun showRecovery() {
        val secret = PinStore.recoverySecret() ?: return
        _state.update { it.copy(recoverySecret = secret) }
    }

    fun hideRecovery() {
        _state.update { it.copy(recoverySecret = null) }
    }

    fun removeRecovery() {
        PinStore.clearRecovery()
        EventLog.log("pin", "Authenticator recovery removed")
        _state.update { it.copy(recoverySet = false, recoverySecret = null) }
    }

    fun startRecovery() {
        if (!PinStore.hasRecovery) return
        _state.update {
            it.copy(
                pinDialog = PinDialog(
                    mode = PinMode.RECOVER,
                    title = text(R.string.recovery_code_title)
                )
            )
        }
    }

    fun submitRecovery(code: String) {
        val dialog = _state.value.pinDialog ?: return
        if (dialog.mode != PinMode.RECOVER) return

        val wait = PinStore.recoveryLockedMillis()
        if (wait > 0) {
            lockDialog(wait)
            return
        }

        if (!PinStore.recoverWithCode(code)) {
            EventLog.log("pin", "Wrong authenticator code")
            if (PinStore.recoveryLockedMillis() > 0) {
                lockDialog(PinStore.recoveryLockedMillis())
            } else {
                updateDialog { it.copy(error = text(R.string.recovery_error_wrong)) }
            }
            return
        }

        EventLog.log("pin", "PIN cleared with an authenticator code")
        _state.update {
            it.copy(pinDialog = null, pinSet = false, recoverySet = false, recoverySecret = null)
        }
    }

    // MARK: - Helpers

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
                PinStore.clearRecovery()
                EventLog.log("pin", "Parent PIN removed")
                _state.update { it.copy(pinSet = false, recoverySet = false, recoverySecret = null) }
            }
            After.ChangePin -> {
                _state.update {
                    it.copy(
                        pinDialog = PinDialog(
                            mode = PinMode.CREATE,
                            title = text(R.string.pin_create_new_title)
                        )
                    )
                }
            }
            is After.RemoveSite -> {
                Sites.remove(after.site)
                EventLog.log("site", "Removed ${after.site}")
            }
            is After.RemoveKeyword -> {
                Keywords.remove(after.keyword)
                EventLog.log("keyword", "Removed keyword ${after.keyword}")
            }
        }
    }

    private fun updateDialog(change: (PinDialog) -> PinDialog) {
        _state.update { state ->
            state.copy(pinDialog = state.pinDialog?.let(change))
        }
    }

    private fun lockDialog(remaining: Long) {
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
                pinSet = PinStore.isSet,
                recoverySet = PinStore.hasRecovery,
                scheduleOn = Schedule.enabled,
                scheduleStart = Schedule.startMinute,
                scheduleEnd = Schedule.endMinute
            )
        }
    }

    private fun lockoutMessage(millis: Long): String {
        val seconds = ((millis + 999) / 1000).coerceAtLeast(1)
        if (seconds < 60) {
            return text(R.string.lockout_seconds, seconds.toInt())
        }
        val minutes = (seconds + 59) / 60
        return if (minutes == 1L) {
            text(R.string.lockout_minute)
        } else {
            text(R.string.lockout_minutes, minutes.toInt())
        }
    }

    private fun text(id: Int, vararg args: Any): String =
        getApplication<Application>().getString(id, *args)
}
