package com.joshc.netlock.vm

import android.app.Application
import android.content.Intent
import android.provider.Settings
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.admin.AppLockService
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Sites
import com.joshc.netlock.family.FamilyLink
import com.joshc.netlock.data.Stats
import com.joshc.netlock.data.Totp
import com.joshc.netlock.vpn.FilterState
import com.joshc.netlock.vpn.FilterVpnService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

class MainViewModel(app: Application) : AndroidViewModel(app) {

    enum class PinMode { VERIFY, CREATE, CONFIRM, RECOVER }

    /** What runs when the PIN is accepted. */
    sealed interface After {
        data object Stop : After
        data object Pause : After
        data object RemovePin : After
        data object ChangePin : After
        data object UnlockApps : After
        data class UninstallBlocked(val blocked: Boolean) : After
        data class ToggleApp(val packageName: String) : After
        data class RemoveSite(val site: String) : After
        data class RemoveKeyword(val keyword: String) : After
        data class AdultFilter(val enabled: Boolean) : After
        data class GamblingFilter(val enabled: Boolean) : After
        data class SafeSearch(val enabled: Boolean) : After
        data class SetLimit(val packageName: String, val minutes: Int?) : After
        data class SetScheduleEnabled(val enabled: Boolean) : After
        data class SetScheduleTime(val start: Int, val end: Int) : After
        data class SetScheduleApps(val apps: Set<String>) : After
        data object UnlinkFamily : After
        data object UnlockParentOnly : After
        data object AllowSettings : After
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
        val weekly: List<Stats.Day> = emptyList(),
        val topHosts: List<Stats.HostCount> = emptyList(),
        val lastWeekBlocked: Long = 0,
        val topApps: List<AppRules.UsedApp> = emptyList(),
        val owner: Boolean = false,
        val managedApps: List<AdminManager.ManagedApp> = emptyList(),
        val selectedApps: List<String> = emptyList(),
        val parentBlockedApps: List<String> = emptyList(),
        val parentOnly: Boolean = false,
        val parentOnlyUnlocked: Boolean = false,
        val lockChoice: Boolean = false,
        val appsLocked: Boolean = false,
        val uninstallBlocked: Boolean = false,
        val appsUninstallBlocked: Boolean = false,
        val appsInstallsBlocked: Boolean = false,
        val alwaysOn: Boolean = false,
        val onboardingDone: Boolean = false,
        val adultFilter: Boolean = true,
        val gamblingFilter: Boolean = true,
        val safeSearch: Boolean = true,
        val allowOtherVPN: Boolean = false,
        val adminActive: Boolean = false,
        val adminSetupRequest: Int = 0,
        val appLockService: Boolean = false,
        val appLockDialog: Boolean = false,
        val restrictedGuide: Boolean = false,
        val appLimits: Map<String, Int> = emptyMap(),
        val usageAccess: Boolean = false,
        val appScheduleOn: Boolean = false,
        val appScheduleStart: Int = 21 * 60,
        val appScheduleEnd: Int = 7 * 60,
        val appScheduleApps: Set<String> = emptySet(),
        val family: FamilyLink.State = FamilyLink.State(),
        val showFamilyLink: Boolean = false
    )

    private val _state = MutableStateFlow(
        UiState(
            pinSet = PinStore.isSet,
            keywords = Keywords.current(),
            recoverySet = PinStore.hasRecovery,
            scheduleOn = Schedule.enabled,
            scheduleStart = Schedule.startMinute,
            scheduleEnd = Schedule.endMinute,
            onboardingDone = Prefs.onboardingDone,
            adultFilter = Prefs.adultFilter,
            gamblingFilter = Prefs.gamblingFilter,
            safeSearch = Prefs.safeSearch,
            allowOtherVPN = Prefs.allowOtherVPN,
            family = FamilyLink.state.value
        )
    )
    val state: StateFlow<UiState> = _state

    /** The first PIN entry while a new PIN waits for its confirmation. */
    private var pendingPin: String? = null

    /** Shows the "App lock is off after an update" prompt once per launch. */
    private var appLockPromptShown = false

    /** Shows the restricted settings guide once per launch. */
    private var restrictedGuideShown = false

    init {
        viewModelScope.launch {
            AppLockService.connected.collect { refreshManaged() }
        }
        viewModelScope.launch {
            FilterState.running.collect { running ->
                _state.update { it.copy(running = running) }
                if (running) {
                    runCanary()
                }
            }
        }
        viewModelScope.launch {
            FilterState.revoked.collect { revoked -> _state.update { it.copy(revoked = revoked) } }
        }
        // The counters change on every lookup. Read them once a second so a
        // busy network does not recompose the screens on every packet.
        viewModelScope.launch {
            while (true) {
                _state.update {
                    it.copy(queries = FilterState.queries.value, blocked = FilterState.blocked.value)
                }
                delay(1_000)
            }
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
        viewModelScope.launch {
            Stats.flow.collect { weekly -> _state.update { it.copy(weekly = weekly) } }
        }
        viewModelScope.launch {
            FamilyLink.state.collect { family ->
                val previous = _state.value.family
                _state.update { it.copy(family = family) }
                if (family.revision != previous.revision) {
                    refreshFlags()
                    refreshManaged()
                }
            }
        }
        refreshFlags()
        refreshManaged()
        checkSettingsBlocked()
        FamilyLink.tick(getApplication())
    }

    /** Clears the in-memory child state after a factory reset on this phone. */
    fun resetLocalState() {
        pendingPin = null
        appLockPromptShown = false
        restrictedGuideShown = false
        _state.value = UiState(
            pinSet = PinStore.isSet,
            keywords = Keywords.current(),
            recoverySet = PinStore.hasRecovery,
            scheduleOn = Schedule.enabled,
            scheduleStart = Schedule.startMinute,
            scheduleEnd = Schedule.endMinute,
            onboardingDone = Prefs.onboardingDone,
            adultFilter = Prefs.adultFilter,
            gamblingFilter = Prefs.gamblingFilter,
            safeSearch = Prefs.safeSearch,
            allowOtherVPN = Prefs.allowOtherVPN,
            family = FamilyLink.state.value
        )
    }

    /** Called when the app comes back to the foreground. */
    fun refresh() {
        // If the filter was taken over and no wait for the allowed hour is
        // running, take the VPN slot back now instead of waiting for an alarm.
        if (Prefs.wanted && !Prefs.paused && !FilterState.running.value &&
            Prefs.reconnectAt <= System.currentTimeMillis()
        ) {
            FilterVpnService.start(getApplication())
        }
        refreshFlags()
        refreshManaged()
        checkSettingsBlocked()
        if (_state.value.running) runCanary()
        FamilyLink.tick(getApplication())
    }

    /** After a Settings page was closed, ask for the PIN to allow it for 2 minutes. */
    private fun checkSettingsBlocked() {
        if (!AdminManager.consumeSettingsBlocked()) return
        val title = text(R.string.pin_settings_allow_title)
        if (_state.value.pinSet) {
            _state.update {
                it.copy(
                    pinDialog = PinDialog(
                        mode = PinMode.VERIFY,
                        title = title,
                        after = After.AllowSettings
                    )
                )
            }
        } else {
            _state.update { it.copy(message = text(R.string.settings_blocked_no_pin)) }
        }
    }

    /** Asks for the parent PIN, then opens system Settings for 2 minutes. */
    fun requestAllowSystemSettings() {
        if (!PinStore.isSet) {
            _state.update { it.copy(message = text(R.string.settings_blocked_no_pin)) }
            return
        }
        requirePin(After.AllowSettings, text(R.string.pin_settings_allow_title)) {
            openSystemSettings()
        }
    }

    private fun openSystemSettings() {
        AdminManager.allowAllSystemSettings()
        try {
            getApplication<Application>().startActivity(
                Intent(Settings.ACTION_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (error: Exception) {
            _state.update { it.copy(message = text(R.string.admin_open_error)) }
        }
    }

    // MARK: - Family link

    fun openFamilyLink() {
        _state.update { it.copy(showFamilyLink = true) }
        FamilyLink.tick(getApplication(), force = true)
    }

    fun closeFamilyLink() {
        _state.update { it.copy(showFamilyLink = false) }
    }

    fun beginFamilyPairing() {
        FamilyLink.beginPairing(getApplication())
    }

    fun cancelFamilyPairing() {
        FamilyLink.cancelPairing()
    }

    fun savePhoneName(name: String) {
        FamilyLink.setPhoneName(getApplication(), name)
    }

    fun syncFamilyNow() {
        FamilyLink.tick(getApplication(), force = true)
    }

    fun requestUnlinkFamily() {
        if (_state.value.pinSet) {
            requirePin(After.UnlinkFamily, text(R.string.pin_family_unlink_title)) {
                unlinkFamilyNow()
            }
        } else {
            unlinkFamilyNow()
        }
    }

    private fun unlinkFamilyNow() {
        FamilyLink.unlink(getApplication())
        EventLog.log("family", "Asked a parent to unlink this phone")
    }

    /** Sends a site request to the parent phone. */
    fun requestSite(domain: String, note: String) {
        FamilyLink.requestSite(getApplication(), domain, note)
    }

    // MARK: - Parent lock and requests

    /** A locked settings tab was tapped: offer the PIN or asking the parent. */
    fun openSettingsLock() {
        _state.update { it.copy(lockChoice = true) }
    }

    fun dismissLockChoice() {
        _state.update { it.copy(lockChoice = false) }
    }

    fun usePinForSettingsLock() {
        _state.update {
            it.copy(
                lockChoice = false,
                pinDialog = PinDialog(
                    mode = PinMode.VERIFY,
                    title = text(R.string.pin_settings_title),
                    after = After.UnlockParentOnly
                )
            )
        }
    }

    fun askParentForSettingsLock() {
        _state.update { it.copy(lockChoice = false) }
        askParent(text(R.string.parent_request_settings))
    }

    /** Sends the pending PIN prompt to the parent as a change request. */
    fun askParentFromPin() {
        val title = _state.value.pinDialog?.title ?: text(R.string.parent_request_settings)
        _state.update { it.copy(pinDialog = null) }
        askParent(title)
    }

    private fun askParent(detail: String) {
        if (!_state.value.family.linked) return
        FamilyLink.report("request", detail, buildChange(detail))
        _state.update { it.copy(message = text(R.string.parent_request_sent)) }
    }

    /**
     * Maps a PIN-gated request title to a structured setting change for the
     * parent app. Returns null when the request is not a known setting change.
     */
    private fun buildChange(detail: String): JSONObject? {
        val lower = detail.lowercase()
        return when {
            lower.contains("turn off adult content") ||
                lower.contains(text(R.string.pin_adult_off_title).lowercase()) ->
                JSONObject().put("key", "adultFilter").put("value", false)
            lower.contains("turn off gambling") ||
                lower.contains(text(R.string.pin_gambling_off_title).lowercase()) ->
                JSONObject().put("key", "gamblingFilter").put("value", false)
            lower.contains("turn off the skin filter") ->
                JSONObject().put("key", "skinMask").put("value", false)
            lower.contains("turn off the filter vpn") ||
                lower.contains(text(R.string.pin_stop_title).lowercase()) ->
                JSONObject().put("key", "filterVpn").put("value", false)
            lower.contains("allow other vpn") ->
                JSONObject().put("key", "allowOtherVPN").put("value", !Prefs.allowOtherVPN)
            lower.contains("pause restrictions") ||
                lower.contains(text(R.string.pin_pause_title).lowercase()) ->
                JSONObject().put("key", "paused").put("value", true)
            lower.contains("turn off the schedule") ->
                JSONObject().put("key", "scheduleOn").put("value", false)
            lower.contains("turn off the daily limit") ->
                JSONObject().put("key", "dailyLimit").put("value", 0)
            lower.contains("turn off quiet hours") || lower.contains("turn off bedtime") ->
                JSONObject().put("key", "quietOn").put("value", false)
            lower.contains("allow new app installs") ->
                JSONObject().put("key", "denyInstalls").put("value", false)
            lower.contains("allow netlock to be deleted") ||
                lower.contains(text(R.string.pin_uninstall_title).lowercase()) ->
                JSONObject().put("key", "denyRemoval").put("value", false)
            lower.contains("turn off safe search") ||
                lower.contains(text(R.string.pin_safe_search_title).lowercase()) ->
                JSONObject().put("key", "safeSearch").put("value", false)
            else -> null
        }
    }

    // MARK: - Filter

    fun startService() {
        // The service clears the revoked flag when the filter really starts.
        FilterVpnService.start(getApplication())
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
        FamilyLink.report("setting", "Filter turned off on the child phone")
        stopFilterNow()
    }

    /** Turns the filter off from the parent protection page, with no PIN. */
    fun parentStopFilter() {
        stopFilterNow()
    }

    private fun stopFilterNow() {
        FilterVpnService.stop(getApplication())
        Prefs.wanted = false
        Prefs.paused = false
        Prefs.scheduled = false
        refreshFlags()
    }

    private fun pauseNow() {
        FamilyLink.report("setting", "Filter paused on the child phone")
        FilterVpnService.pause(getApplication())
        Prefs.paused = true
        Prefs.wanted = true
        Prefs.scheduled = false
        refreshFlags()
    }

    /**
     * Off by default. On: another VPN may run for 1 hour before Netlock
     * reconnects. Off: Netlock reconnects as soon as the slot is taken.
     */
    fun setAllowOtherVPN(enabled: Boolean) {
        Prefs.allowOtherVPN = enabled
        EventLog.log(
            "filter",
            if (enabled) "Other VPNs allowed for 1 hour" else "Other VPNs not allowed"
        )
        if (!enabled && Prefs.wanted && !Prefs.paused && !_state.value.running) {
            // Take the slot back now instead of waiting out the hour.
            FilterVpnService.start(getApplication())
        }
        _state.update { it.copy(allowOtherVPN = enabled) }
    }

    // MARK: - Adult content

    /** The bundled adult list is applied by the VPN. A PIN guards switching it off. */
    fun setAdultFilter(enabled: Boolean) {
        if (!enabled && _state.value.pinSet) {
            requirePin(After.AdultFilter(false), text(R.string.pin_adult_off_title)) {
                setAdultFilterNow(false)
            }
            return
        }
        setAdultFilterNow(enabled)
    }

    private fun setAdultFilterNow(enabled: Boolean) {
        FamilyLink.report("setting", if (enabled) "Adult filter on" else "Adult filter off")
        applyAdultFilter(enabled)
    }

    /** Adult content switch on the parent protection page, with no PIN. */
    fun parentSetAdultFilter(enabled: Boolean) {
        applyAdultFilter(enabled)
    }

    private fun applyAdultFilter(enabled: Boolean) {
        Prefs.adultFilter = enabled
        EventLog.log(
            "filter",
            if (enabled) "Adult content filter on" else "Adult content filter off"
        )
        _state.update { it.copy(adultFilter = enabled) }
    }

    // MARK: - Gambling

    /** The bundled gambling list is applied by the VPN. A PIN guards switching it off. */
    fun setGamblingFilter(enabled: Boolean) {
        if (!enabled && _state.value.pinSet) {
            requirePin(After.GamblingFilter(false), text(R.string.pin_gambling_off_title)) {
                setGamblingFilterNow(false)
            }
            return
        }
        setGamblingFilterNow(enabled)
    }

    private fun setGamblingFilterNow(enabled: Boolean) {
        FamilyLink.report("setting", if (enabled) "Gambling filter on" else "Gambling filter off")
        applyGamblingFilter(enabled)
    }

    /** Gambling switch on the parent protection page, with no PIN. */
    fun parentSetGamblingFilter(enabled: Boolean) {
        applyGamblingFilter(enabled)
    }

    private fun applyGamblingFilter(enabled: Boolean) {
        Prefs.gamblingFilter = enabled
        EventLog.log(
            "filter",
            if (enabled) "Gambling filter on" else "Gambling filter off"
        )
        _state.update { it.copy(gamblingFilter = enabled) }
    }

    /** Safe search can be turned off with the PIN when one is set. */
    fun setSafeSearch(enabled: Boolean) {
        if (!enabled && _state.value.pinSet) {
            requirePin(After.SafeSearch(false), text(R.string.pin_safe_search_title)) {
                setSafeSearchNow(false)
            }
            return
        }
        setSafeSearchNow(enabled)
    }

    private fun setSafeSearchNow(enabled: Boolean) {
        Prefs.safeSearch = enabled
        EventLog.log(
            "filter",
            if (enabled) "Safe search on" else "Safe search off"
        )
        _state.update { it.copy(safeSearch = enabled) }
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

    // MARK: - App limits and schedule

    fun openUsageAccess() {
        AdminManager.allowSystemSettings(AdminManager.SettingsPass.USAGE)
        try {
            getApplication<Application>().startActivity(
                AppRules.usageAccessIntent()
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (error: Exception) {
            _state.update { it.copy(message = text(R.string.admin_open_error)) }
        }
    }

    /** Changing or removing a limit needs the PIN when one is set. */
    fun setAppLimit(packageName: String, minutes: Int?) {
        if (_state.value.pinSet) {
            requirePin(After.SetLimit(packageName, minutes), text(R.string.pin_limits_title)) {
                setAppLimitNow(packageName, minutes)
            }
        } else {
            setAppLimitNow(packageName, minutes)
        }
    }

    private fun setAppLimitNow(packageName: String, minutes: Int?) {
        AppRules.setLimit(packageName, minutes)
        EventLog.log(
            "limits",
            if (minutes == null) "Removed limit for $packageName" else "Limit $packageName to $minutes min a day"
        )
        _state.update { it.copy(appLimits = AppRules.limits()) }
    }

    fun setAppScheduleEnabled(enabled: Boolean) {
        if (enabled) {
            setScheduleEnabledNow(true)
        } else if (_state.value.pinSet) {
            requirePin(After.SetScheduleEnabled(false), text(R.string.pin_schedule_title)) {
                setScheduleEnabledNow(false)
            }
        } else {
            setScheduleEnabledNow(false)
        }
    }

    private fun setScheduleEnabledNow(enabled: Boolean) {
        AppRules.scheduleEnabled = enabled
        EventLog.log(
            "schedule",
            if (enabled) {
                "App schedule on ${Schedule.label(AppRules.scheduleStart)} to ${Schedule.label(AppRules.scheduleEnd)}"
            } else {
                "App schedule off"
            }
        )
        _state.update { it.copy(appScheduleOn = enabled) }
    }

    fun setScheduleTime(start: Int, end: Int) {
        val run = { setScheduleTimeNow(start, end) }
        if (_state.value.pinSet) {
            requirePin(After.SetScheduleTime(start, end), text(R.string.pin_schedule_title)) { run() }
        } else {
            run()
        }
    }

    private fun setScheduleTimeNow(start: Int, end: Int) {
        AppRules.scheduleStart = start
        AppRules.scheduleEnd = end
        _state.update {
            it.copy(appScheduleStart = AppRules.scheduleStart, appScheduleEnd = AppRules.scheduleEnd)
        }
    }

    fun setScheduleApps(apps: Set<String>) {
        if (_state.value.pinSet) {
            requirePin(After.SetScheduleApps(apps), text(R.string.pin_schedule_title)) {
                setScheduleAppsNow(apps)
            }
        } else {
            setScheduleAppsNow(apps)
        }
    }

    private fun setScheduleAppsNow(apps: Set<String>) {
        AppRules.setScheduleApps(apps)
        _state.update { it.copy(appScheduleApps = apps) }
    }

    // MARK: - Managed mode

    fun refreshManaged() {
        val serviceOn = AdminManager.isAppLockServiceOn()
        if (serviceOn) Prefs.appLockServiceWanted = true
        val owner = AdminManager.isOwner
        _state.update {
            it.copy(
                owner = owner,
                adminActive = AdminManager.isAdminActive,
                appLockService = serviceOn,
                selectedApps = AdminManager.selectedApps(),
                parentBlockedApps = AdminManager.effectiveParentBlockedApps(),
                appsLocked = AdminManager.appsLocked(),
                uninstallBlocked = AdminManager.isUninstallBlocked(),
                appsUninstallBlocked = AdminManager.isAppsUninstallBlocked(),
                appsInstallsBlocked = AdminManager.isInstallsBlocked(),
                alwaysOn = AdminManager.isAlwaysOn()
            )
        }
        maybeShowAppLockPrompt(owner)
        // Reading every app label is slow, so keep it off the main thread.
        viewModelScope.launch {
            val apps = withContext(Dispatchers.IO) {
                if (owner) {
                    AdminManager.syncAppsUninstallBlock()
                    AdminManager.setInstallsBlocked(AdminManager.isInstallsBlocked())
                }
                AdminManager.launchableApps()
            }
            _state.update { it.copy(managedApps = apps) }
        }
    }

    /** Android turns off the App lock service on some updates. Prompt to fix it. */
    private fun maybeShowAppLockPrompt(owner: Boolean) {
        // The system setting is the truth. A service that is on but still
        // binding is not off, so do not warn about it.
        if (AdminManager.isAppLockServiceOn()) {
            appLockPromptShown = false
            if (_state.value.appLockDialog) _state.update { it.copy(appLockDialog = false) }
            return
        }
        if (Prefs.appLockServiceWanted && !owner && !appLockPromptShown) {
            appLockPromptShown = true
            _state.update { it.copy(appLockDialog = true) }
        }
    }

    fun openAppLockFromDialog() {
        _state.update { it.copy(appLockDialog = false) }
        openAppLockSetup()
    }

    fun dismissAppLockDialog() {
        _state.update { it.copy(appLockDialog = false) }
    }

    /**
     * Asks the screen to open the system dialog that turns on Device Admin.
     * Android closes that dialog when it starts as a new task, so the screen
     * starts it from the activity instead of from here.
     */
    fun openAdminSetup() {
        if (AdminManager.adminActivationIntent() == null) return
        _state.update { it.copy(adminSetupRequest = it.adminSetupRequest + 1) }
    }

    fun adminSetupHandled() {
        _state.update { it.copy(adminSetupRequest = 0) }
    }

    fun adminSetupFailed() {
        _state.update { it.copy(message = text(R.string.admin_open_error)) }
    }

    /**
     * Opens Accessibility settings to turn on the App lock service. On Android
     * 13+ a sideloaded app must first allow restricted settings in App info,
     * so a guide shows once before the Accessibility screen.
     */
    fun openAppLockSetup() {
        if (!AdminManager.isAppLockServiceOn() &&
            AdminManager.needsRestrictedSettingsUnlock() &&
            !restrictedGuideShown
        ) {
            restrictedGuideShown = true
            _state.update { it.copy(restrictedGuide = true) }
            return
        }
        openAccessibilitySettings()
    }

    fun dismissRestrictedGuide() {
        _state.update { it.copy(restrictedGuide = false) }
    }

    /** Opens App info so the user can tap the menu and allow restricted settings. */
    fun openAppInfoFromGuide() {
        _state.update { it.copy(restrictedGuide = false) }
        val intent = AdminManager.appDetailsIntent() ?: return
        AdminManager.allowSystemSettings(AdminManager.SettingsPass.APP_INFO)
        try {
            getApplication<Application>().startActivity(
                intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (error: Exception) {
            _state.update { it.copy(message = text(R.string.admin_open_error)) }
        }
    }

    /** Opens Accessibility settings from the restricted settings guide. */
    fun openAccessibilityFromGuide() {
        _state.update { it.copy(restrictedGuide = false) }
        openAccessibilitySettings()
    }

    private fun openAccessibilitySettings() {
        try {
            getApplication<Application>().startActivity(
                AdminManager.accessibilitySettingsIntent()
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (error: Exception) {
            _state.update { it.copy(message = text(R.string.admin_open_error)) }
        }
    }

    /** Picking an app needs the PIN once apps are actually locked. */
    fun toggleLockedApp(packageName: String) {
        if (_state.value.appsLocked || _state.value.parentBlockedApps.isNotEmpty()) {
            requirePin(
                After.ToggleApp(packageName),
                text(R.string.pin_change_apps_title)
            ) { toggleLockedAppNow(packageName) }
            return
        }
        toggleLockedAppNow(packageName)
    }

    private fun toggleLockedAppNow(packageName: String) {
        val local = _state.value.selectedApps
        val parent = AdminManager.effectiveParentBlockedApps()
        val parentApps = AdminManager.parentBlockedApps()
        if (packageName in local || packageName in parent) {
            if (packageName in local) AdminManager.setSelectedApps(local - packageName)
            if (packageName in parentApps) AdminManager.dismissParentBlockedApps(listOf(packageName))
            EventLog.log("admin", "Removed $packageName")
        } else {
            AdminManager.setSelectedApps(local + packageName)
            EventLog.log("admin", "Selected $packageName")
        }
        _state.update {
            it.copy(
                selectedApps = AdminManager.selectedApps(),
                parentBlockedApps = AdminManager.effectiveParentBlockedApps()
            )
        }
    }

    /** Locking apps needs no PIN; unlocking them does. */
    fun requestAppsLock(locked: Boolean) {
        if (locked && !AdminManager.canLockApps()) {
            _state.update { it.copy(message = text(R.string.app_lock_need_service)) }
            return
        }
        if (!locked && _state.value.pinSet) {
            requirePin(After.UnlockApps, text(R.string.pin_unlock_apps_title)) {
                setAppsLockedNow(false)
            }
        } else {
            setAppsLockedNow(locked)
        }
    }

    /** Lock or unlock apps from the parent protection page, with no PIN. */
    fun parentSetAppsLock(locked: Boolean) {
        if (locked && !AdminManager.canLockApps()) {
            _state.update { it.copy(message = text(R.string.app_lock_need_service)) }
            return
        }
        setAppsLockedNow(locked)
    }

    private fun setAppsLockedNow(locked: Boolean) {
        AdminManager.setAppsLocked(locked)
        if (locked) {
            // Locking apps again brings back the parent's list.
            AdminManager.clearDismissedParentBlockedApps()
        } else {
            // A parent PIN unlocks every app, including parent-chosen apps.
            AdminManager.dismissParentBlockedApps(AdminManager.effectiveParentBlockedApps())
        }
        EventLog.log("admin", if (locked) "Apps locked" else "Apps unlocked")
        _state.update {
            it.copy(
                appsLocked = locked,
                selectedApps = AdminManager.selectedApps(),
                parentBlockedApps = AdminManager.effectiveParentBlockedApps()
            )
        }
    }

    /** Blocking uninstall needs no PIN; allowing uninstall does. */
    fun requestUninstallBlocked(blocked: Boolean) {
        if (blocked && !AdminManager.isOwner && !AdminManager.isAdminActive) {
            _state.update { it.copy(message = text(R.string.uninstall_needs_admin)) }
            return
        }
        if (!blocked && _state.value.pinSet) {
            requirePin(After.UninstallBlocked(false), text(R.string.pin_uninstall_title)) {
                setUninstallNow(false)
            }
        } else {
            setUninstallNow(blocked)
        }
    }

    private fun setUninstallNow(blocked: Boolean) {
        AdminManager.setUninstallBlocked(blocked)
        EventLog.log("admin", if (blocked) "Uninstall blocked" else "Uninstall allowed")
        _state.update { it.copy(uninstallBlocked = blocked) }
    }

    /** Blocks or allows uninstalling the other apps on this phone. */
    fun setAppsUninstallBlocked(blocked: Boolean) {
        AdminManager.setAppsUninstallBlocked(blocked)
        EventLog.log("admin", if (blocked) "App uninstall blocked" else "App uninstall allowed")
        _state.update { it.copy(appsUninstallBlocked = AdminManager.isAppsUninstallBlocked()) }
    }

    /** Blocks or allows installing new apps on this phone. Device Owner only. */
    fun setAppsInstallsBlocked(blocked: Boolean) {
        AdminManager.setInstallsBlocked(blocked)
        EventLog.log("admin", if (blocked) "App installs blocked" else "App installs allowed")
        _state.update { it.copy(appsInstallsBlocked = AdminManager.isInstallsBlocked()) }
    }

    fun completeOnboarding() {
        Prefs.onboardingDone = true
        _state.update { it.copy(onboardingDone = true) }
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
                pendingPin = pin
                _state.update {
                    it.copy(
                        pinDialog = PinDialog(
                            mode = PinMode.CONFIRM,
                            title = text(R.string.pin_confirm_title),
                            after = dialog.after
                        )
                    )
                }
            }

            PinMode.CONFIRM -> {
                if (pin != pendingPin) {
                    pendingPin = null
                    _state.update {
                        it.copy(
                            pinDialog = PinDialog(
                                mode = PinMode.CREATE,
                                title = text(R.string.pin_create_title),
                                after = dialog.after,
                                error = text(R.string.pin_error_mismatch)
                            )
                        )
                    }
                    return
                }
                pendingPin = null
                if (!PinStore.save(pin)) {
                    updateDialog { it.copy(error = text(R.string.pin_error_save)) }
                    return
                }
                EventLog.log("pin", "Parent PIN set")
                _state.update { it.copy(pinDialog = null, pinSet = true) }
                dialog.after?.let(::execute)
            }

            PinMode.VERIFY -> {
                if (PinStore.isLockedOut) {
                    lockDialog(PinStore.remainingMillis())
                    return
                }
                if (!PinStore.verify(pin)) {
                    EventLog.log("pin", "Wrong parent PIN")
                    FamilyLink.report("pin", "Wrong parent PIN entered")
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
            After.UnlockApps -> setAppsLockedNow(false)
            is After.UninstallBlocked -> setUninstallNow(after.blocked)
            is After.ToggleApp -> toggleLockedAppNow(after.packageName)
            is After.RemoveSite -> {
                Sites.remove(after.site)
                EventLog.log("site", "Removed ${after.site}")
            }
            is After.RemoveKeyword -> {
                Keywords.remove(after.keyword)
                EventLog.log("keyword", "Removed keyword ${after.keyword}")
            }
            is After.AdultFilter -> setAdultFilterNow(after.enabled)
            is After.GamblingFilter -> setGamblingFilterNow(after.enabled)
            is After.SafeSearch -> setSafeSearchNow(after.enabled)
            is After.SetLimit -> setAppLimitNow(after.packageName, after.minutes)
            is After.SetScheduleEnabled -> setScheduleEnabledNow(after.enabled)
            is After.SetScheduleTime -> setScheduleTimeNow(after.start, after.end)
            is After.SetScheduleApps -> setScheduleAppsNow(after.apps)
            After.UnlinkFamily -> unlinkFamilyNow()
            After.UnlockParentOnly -> _state.update { it.copy(parentOnlyUnlocked = true) }
            After.AllowSettings -> openSystemSettings()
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
        val only = Prefs.parentOnly
        val unlocked = if (only) _state.value.parentOnlyUnlocked else false
        _state.update {
            it.copy(
                wanted = Prefs.wanted,
                paused = Prefs.paused,
                revoked = Prefs.revoked,
                pinSet = PinStore.isSet,
                recoverySet = PinStore.hasRecovery,
                scheduleOn = Schedule.enabled,
                scheduleStart = Schedule.startMinute,
                scheduleEnd = Schedule.endMinute,
                onboardingDone = Prefs.onboardingDone,
                adultFilter = Prefs.adultFilter,
                gamblingFilter = Prefs.gamblingFilter,
                safeSearch = Prefs.safeSearch,
                allowOtherVPN = Prefs.allowOtherVPN,
                parentOnly = only,
                parentOnlyUnlocked = unlocked,
                weekly = Stats.recent(),
                topHosts = Stats.topHosts(),
                lastWeekBlocked = Stats.comparison().lastWeek,
                appLimits = AppRules.limits(),
                usageAccess = AppRules.hasUsageAccess(getApplication()),
                appScheduleOn = AppRules.scheduleEnabled,
                appScheduleStart = AppRules.scheduleStart,
                appScheduleEnd = AppRules.scheduleEnd,
                appScheduleApps = AppRules.scheduleApps(),
                family = FamilyLink.state.value
            )
        }
        // Usage stats, app labels and the widget update are slow, so keep them
        // off the main thread.
        viewModelScope.launch {
            val app = getApplication<Application>()
            val apps = withContext(Dispatchers.IO) {
                // Save today's screen time and limit for the child's week view.
                val measured = AppRules.hasUsageAccess(app)
                val usedMinutes = if (measured) {
                    (AppRules.totalUsedTodayMillis(app) / 60_000L).toInt()
                } else {
                    0
                }
                Stats.recordDailyGoal(usedMinutes, AppRules.parentDailyLimit, measured)
                com.joshc.netlock.widget.NetlockWidget.update(app)
                AppRules.topUsedApps(app)
            }
            _state.update { it.copy(topApps = apps) }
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
