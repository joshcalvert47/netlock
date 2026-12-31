package com.joshc.netlock.family

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.provider.Settings
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.data.Allowlist
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.AppRules.ExtraSchedule
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.SecretStore
import com.joshc.netlock.data.Sites
import com.joshc.netlock.vpn.FilterState
import com.joshc.netlock.vpn.FilterVpnService
import com.joshc.netlock.vpn.ScheduleReceiver
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** A site the parent allowed, with an optional end time in milliseconds. */
data class AllowedSite(val domain: String, val until: Long? = null)

/** A site request the child phone sent to a parent. */
data class SiteRequest(
    val id: String,
    val domain: String,
    val note: String = "",
    val state: String = "open",
    val at: Long = 0,
    val decidedAt: Long? = null,
    val until: Long? = null
) {
    fun fromJson(json: JSONObject): SiteRequest = SiteRequest(
        id = json.optString("id"),
        domain = json.optString("domain"),
        note = json.optString("note"),
        state = json.optString("state").ifEmpty { "open" },
        at = json.optLong("at", 0),
        decidedAt = if (json.has("decidedAt") && !json.isNull("decidedAt")) json.optLong("decidedAt") else null,
        until = if (json.has("until") && !json.isNull("until")) json.optLong("until").takeIf { it > 0 } else null
    )

    companion object {
        fun listFromJson(array: JSONArray?): List<SiteRequest> {
            if (array == null) return emptyList()
            val out = ArrayList<SiteRequest>()
            for (index in 0 until array.length()) {
                val item = array.optJSONObject(index) ?: continue
                val request = SiteRequest("", "").fromJson(item)
                if (request.id.isNotEmpty() && request.domain.isNotEmpty()) out.add(request)
            }
            return out
        }
    }
}

/** One app with a daily time limit. */
data class AppLimit(val id: String, val minutes: Int)

/** The settings a parent phone can change on this phone. */
data class FamilySettings(
    val adultFilter: Boolean = true,
    val gamblingFilter: Boolean = true,
    val skinMask: Boolean = false,
    val filterVpn: Boolean = true,
    val safeSearch: Boolean = true,
    val sites: List<String> = emptyList(),
    val allow: List<AllowedSite> = emptyList(),
    val keywords: List<String> = emptyList(),
    val blockedApps: List<String> = emptyList(),
    val appsLocked: Boolean = false,
    val appLimits: List<AppLimit> = emptyList(),
    val scheduleOn: Boolean = false,
    val scheduleStart: Int = 21 * 60,
    val scheduleEnd: Int = 7 * 60,
    val scheduleApps: List<String> = emptyList(),
    val extraSchedules: List<ExtraSchedule> = emptyList(),
    val quietOn: Boolean = false,
    val quietStart: Int = 21 * 60,
    val quietEnd: Int = 7 * 60,
    val paused: Boolean = false,
    val dailyLimit: Int = 0,
    val keepEssentials: Boolean = true,
    val allowOtherVPN: Boolean = false,
    val denyRemoval: Boolean = true,
    val denyInstalls: Boolean = true,
    val parentOnly: Boolean = false,
    val version: Int = 1,
    val updatedAt: Long? = null
) {
    fun toJson(): JSONObject {
        val allowArray = JSONArray()
        for (entry in allow) {
            val item = JSONObject().put("domain", entry.domain)
            if (entry.until != null) item.put("until", entry.until) else item.put("until", JSONObject.NULL)
            allowArray.put(item)
        }
        val limitArray = JSONArray()
        for (limit in appLimits) {
            limitArray.put(JSONObject().put("id", limit.id).put("minutes", limit.minutes))
        }
        val scheduleArray = JSONArray()
        for (entry in extraSchedules.take(5)) {
            scheduleArray.put(
                JSONObject()
                    .put("id", entry.id)
                    .put("label", entry.label)
                    .put("on", entry.on)
                    .put("start", entry.start)
                    .put("end", entry.end)
            )
        }
        return JSONObject()
            .put("adultFilter", adultFilter)
            .put("gamblingFilter", gamblingFilter)
            .put("skinMask", skinMask)
            .put("filterVpn", filterVpn)
            .put("safeSearch", safeSearch)
            .put("sites", JSONArray(sites))
            .put("allow", allowArray)
            .put("keywords", JSONArray(keywords))
            .put("blockedApps", JSONArray(blockedApps))
            .put("appsLocked", appsLocked)
            .put("appLimits", limitArray)
            .put("scheduleOn", scheduleOn)
            .put("scheduleStart", scheduleStart)
            .put("scheduleEnd", scheduleEnd)
            .put("scheduleApps", JSONArray(scheduleApps))
            .put("extraSchedules", scheduleArray)
            .put("quietOn", quietOn)
            .put("quietStart", quietStart)
            .put("quietEnd", quietEnd)
            .put("paused", paused)
            .put("dailyLimit", dailyLimit)
            .put("keepEssentials", keepEssentials)
            .put("allowOtherVPN", allowOtherVPN)
            .put("denyRemoval", denyRemoval)
            .put("denyInstalls", denyInstalls)
            .put("parentOnly", parentOnly)
            .put("version", version)
            .let { if (updatedAt != null) it.put("updatedAt", updatedAt) else it }
    }

    companion object {
        private fun strings(json: JSONObject, name: String): List<String> {
            val out = ArrayList<String>()
            json.optJSONArray(name)?.let { array ->
                for (index in 0 until array.length()) {
                    array.optString(index).takeIf { it.isNotBlank() }?.let(out::add)
                }
            }
            return out
        }

        fun fromJson(json: JSONObject): FamilySettings {
            val sites = strings(json, "sites")
            val allow = ArrayList<AllowedSite>()
            json.optJSONArray("allow")?.let { array ->
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val domain = item.optString("domain").trim().lowercase()
                    if (domain.isEmpty()) continue
                    val until = if (item.isNull("until")) null else item.optLong("until").takeIf { it > 0 }
                    allow.add(AllowedSite(domain, until))
                }
            }
            val limits = ArrayList<AppLimit>()
            json.optJSONArray("appLimits")?.let { array ->
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val id = item.optString("id").trim()
                    val minutes = item.optInt("minutes", 0)
                    if (id.isNotEmpty() && minutes > 0) limits.add(AppLimit(id, minutes))
                }
            }
            val extra = ArrayList<ExtraSchedule>()
            json.optJSONArray("extraSchedules")?.let { array ->
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val start = item.optInt("start", 15 * 60).coerceIn(0, 1439)
                    val end = item.optInt("end", 17 * 60).coerceIn(0, 1439)
                    extra.add(
                        ExtraSchedule(
                            id = item.optString("id").ifEmpty { "extra-$index" },
                            label = item.optString("label").ifEmpty { "Schedule" },
                            on = item.optBoolean("on", true),
                            start = start,
                            end = end
                        )
                    )
                }
            }
            return FamilySettings(
                adultFilter = json.optBoolean("adultFilter", true),
                gamblingFilter = json.optBoolean("gamblingFilter", true),
                skinMask = false,
                filterVpn = json.optBoolean("filterVpn", true),
                safeSearch = json.optBoolean("safeSearch", true),
                sites = sites,
                allow = allow,
                keywords = strings(json, "keywords"),
                blockedApps = strings(json, "blockedApps"),
                appsLocked = json.optBoolean("appsLocked", false),
                appLimits = limits,
                scheduleOn = json.optBoolean("scheduleOn", false),
                scheduleStart = json.optInt("scheduleStart", 21 * 60),
                scheduleEnd = json.optInt("scheduleEnd", 7 * 60),
                scheduleApps = strings(json, "scheduleApps"),
                extraSchedules = extra,
                quietOn = json.optBoolean("quietOn", false),
                quietStart = json.optInt("quietStart", 21 * 60),
                quietEnd = json.optInt("quietEnd", 7 * 60),
                paused = json.optBoolean("paused", false),
                dailyLimit = json.optInt("dailyLimit", 0),
                keepEssentials = json.optBoolean("keepEssentials", true),
                allowOtherVPN = json.optBoolean("allowOtherVPN", false),
                denyRemoval = json.optBoolean("denyRemoval", true),
                denyInstalls = json.optBoolean("denyInstalls", true),
                parentOnly = json.optBoolean("parentOnly", false),
                version = json.optInt("version", 1),
                updatedAt = if (json.has("updatedAt") && !json.isNull("updatedAt")) json.optLong("updatedAt") else null
            )
        }
    }
}

/**
 * Links this phone to a parent phone through the family Worker.
 *
 * The phone keeps `childId` and `secret` and never sends them to the parent.
 * Settings flow one way (parent to child); status flows the other way (child
 * to parent). Nothing here stops the filter: when the server is unreachable the
 * phone keeps filtering with its last settings.
 */
object FamilyLink {
    const val SERVER = "https://netlock.jcalv.workers.dev"
    const val SYNC_INTERVAL_MS = 15 * 60 * 1000L

    data class State(
        val childId: String? = null,
        val linked: Boolean = false,
        val parentName: String? = null,
        /** The name the parent phone shows for this phone. Empty means the system name. */
        val phoneName: String = "",
        val linkCode: String? = null,
        val codeExpiresAt: Long = 0L,
        val lastSyncAt: Long = 0L,
        val lastSyncMessage: String? = null,
        val lastError: String? = null,
        val isPairing: Boolean = false,
        val isSyncing: Boolean = false,
        val isRequesting: Boolean = false,
        /** Site requests sent to the parent, newest first. */
        val requests: List<SiteRequest> = emptyList(),
        /** Changes each time settings from the parent are applied, so UI refreshes. */
        val revision: Int = 0
    )

    class ApiError(val status: Int, message: String) : Exception(message)

    private const val KEY_CHILD_ID = "familyChildId"
    private const val KEY_SECRET = "familySecret"
    private const val KEY_LINKED = "familyLinked"
    private const val KEY_PARENT_NAME = "familyParentName"
    private const val KEY_PHONE_NAME = "familyPhoneName"
    private const val KEY_APPLIED_VERSION = "familyAppliedVersion"
    private const val KEY_CODE = "familyLinkCode"
    private const val KEY_CODE_EXPIRES = "familyCodeExpiresAt"
    private const val KEY_SENT_APPS = "familySentApps"
    private const val KEY_LAST_TICK = "familyLastTick"
    private const val KEY_LAST_STATUS = "familyLastStatus"
    private const val KEY_PUSH_TOKEN = "familyPushToken"

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state

    private lateinit var prefs: SharedPreferences
    private var appContext: Context? = null
    private var pollJob: Job? = null
    private var initialized = false


    fun init(context: Context) {
        appContext = context.applicationContext
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        val codeExpires = prefs.getLong(KEY_CODE_EXPIRES, 0L)
        val linked = prefs.getBoolean(KEY_LINKED, false)
        if (!linked && codeExpires in 1 until System.currentTimeMillis()) {
            clearStoredCredentials()
        }
        _state.value = State(
            childId = prefs.getString(KEY_CHILD_ID, null),
            linked = prefs.getBoolean(KEY_LINKED, false),
            parentName = prefs.getString(KEY_PARENT_NAME, null),
            phoneName = prefs.getString(KEY_PHONE_NAME, "") ?: "",
            linkCode = prefs.getString(KEY_CODE, null),
            codeExpiresAt = prefs.getLong(KEY_CODE_EXPIRES, 0L)
        )
        initialized = true
        if (_state.value.linked) {
            FamilySyncReceiver.schedule(context)
            requestPushRegistration(context)
        }
    }

    private fun update(change: (State) -> State) {
        _state.value = change(_state.value)
    }

    /** The child secret lives encrypted in the Keystore; never in plain preferences. */
    private fun secret(): String? = appContext?.let { SecretStore.get(it, "netlock", KEY_SECRET) }

    private fun requireContext(): Context? = appContext

    // MARK: - Pairing

    fun beginPairing(context: Context) {
        if (_state.value.isPairing) return
        update { it.copy(isPairing = true, lastError = null) }
        scope.launch {
            try {
                val current = currentSettings()
                val device = deviceName(context)
                val body = JSONObject()
                    .put("name", device)
                    .put("deviceName", device)
                    .put("platform", "android")
                    .put("model", Build.MODEL)
                    .put("settings", current.toJson())
                val data = request(context, "POST", "/pair/start", body = body)
                val childId = data.optString("childId")
                val secret = data.optString("secret")
                val code = data.optString("code")
                val expiresIn = data.optInt("expiresIn", 600)
                val expiresAt = System.currentTimeMillis() + expiresIn * 1000L
                prefs.edit()
                    .putString(KEY_CHILD_ID, childId)
                    .putBoolean(KEY_LINKED, false)
                    .remove(KEY_PARENT_NAME)
                    .remove(KEY_SENT_APPS)
                    .putInt(KEY_APPLIED_VERSION, 0)
                    .putString(KEY_CODE, code)
                    .putLong(KEY_CODE_EXPIRES, expiresAt)
                    .apply()
                SecretStore.put(context.applicationContext, "netlock", KEY_SECRET, secret)
                update {
                    it.copy(
                        childId = childId,
                        linked = false,
                        parentName = null,
                        linkCode = code,
                        codeExpiresAt = expiresAt,
                        isPairing = false,
                        lastError = null
                    )
                }
                startPolling(context)
            } catch (error: Exception) {
                update { it.copy(isPairing = false, lastError = error.message ?: "Could not reach the server.") }
            }
        }
    }

    fun cancelPairing() {
        pollJob?.cancel()
        pollJob = null
        if (!_state.value.linked) clearStoredCredentials()
        prefs.edit().remove(KEY_CODE).remove(KEY_CODE_EXPIRES).apply()
        update { it.copy(linkCode = null, codeExpiresAt = 0L, isPairing = false) }
    }

    private fun startPolling(context: Context) {
        pollJob?.cancel()
        val ctx = context.applicationContext
        pollJob = scope.launch {
            while (true) {
                if (!pollOnce(ctx)) return@launch
                delay(2000)
            }
        }
    }

    /** One poll while waiting for a parent to claim the code. False stops polling. */
    private suspend fun pollOnce(context: Context): Boolean {
        val childId = _state.value.childId ?: return false
        val secret = secret() ?: return false
        val expiresAt = _state.value.codeExpiresAt
        if (expiresAt > 0 && expiresAt <= System.currentTimeMillis()) {
            update { it.copy(lastError = "The code expired. Tap Get Link Code to get a new one.") }
            pollJob = null
            cancelPairing()
            return false
        }
        return try {
            val data = request(context, "GET", "/sync", headers = childHeaders(childId, secret))
            val requests = SiteRequest.listFromJson(data.optJSONArray("requests"))
            if (data.optBoolean("linked", false)) {
                val parentName = data.optString("parentName").takeIf { it.isNotEmpty() }
                val settings = FamilySettings.fromJson(data.optJSONObject("settings") ?: JSONObject())
                prefs.edit()
                    .putBoolean(KEY_LINKED, true)
                    .putString(KEY_PARENT_NAME, parentName)
                    .remove(KEY_CODE)
                    .remove(KEY_CODE_EXPIRES)
                    .putInt(KEY_APPLIED_VERSION, settings.version)
                    .apply()
                update {
                    it.copy(
                        linked = true,
                        parentName = parentName,
                        linkCode = null,
                        codeExpiresAt = 0L,
                        lastError = null,
                        lastSyncAt = System.currentTimeMillis(),
                        lastSyncMessage = "Linked and synced with parent",
                        requests = requests
                    )
                }
                apply(context, settings)
                FamilySyncReceiver.schedule(context)
                requestPushRegistration(context)
                postStatus(context, force = true)
                postApps(context)
                false
            } else {
                update { it.copy(requests = requests) }
                true
            }
        } catch (error: ApiError) {
            if (error.status == 401 || error.status == 404) {
                update { it.copy(lastError = "The link is no longer valid. Tap Get Link Code to try again.") }
                pollJob = null
                cancelPairing()
                false
            } else {
                update { it.copy(lastError = error.message) }
                true
            }
        } catch (error: Exception) {
            update { it.copy(lastError = error.message ?: "Could not reach the server.") }
            true
        }
    }

    // MARK: - Sync

    /** Pulls settings and pushes status. Called by the UI, on start and by the alarm. */
    fun tick(context: Context, force: Boolean = false) {
        if (!initialized) return
        val current = _state.value
        if (current.childId == null || secret() == null) return
        if (!current.linked) {
            if (current.linkCode != null && pollJob?.isActive != true) startPolling(context)
            return
        }
        val now = System.currentTimeMillis()
        if (!force) {
            val last = prefs.getLong(KEY_LAST_TICK, 0L)
            if (now - last < 120_000L) return
        }
        prefs.edit().putLong(KEY_LAST_TICK, now).apply()
        if (current.isSyncing) return
        update { it.copy(isSyncing = true) }
        val ctx = context.applicationContext
        scope.launch {
            try {
                val childId = _state.value.childId ?: return@launch
                val secret = secret() ?: return@launch
                val data = request(ctx, "GET", "/sync", headers = childHeaders(childId, secret))
                val requests = SiteRequest.listFromJson(data.optJSONArray("requests"))
                if (!data.optBoolean("linked", false)) {
                    clearStoredCredentials()
                    update {
                        it.copy(
                            childId = null,
                            linked = false,
                            parentName = null,
                            lastError = "A parent unlinked this phone.",
                            isSyncing = false,
                            requests = emptyList(),
                            revision = it.revision + 1
                        )
                    }
                    return@launch
                }
                val parentName = data.optString("parentName").takeIf { it.isNotEmpty() }
                val settings = FamilySettings.fromJson(data.optJSONObject("settings") ?: JSONObject())
                prefs.edit().putString(KEY_PARENT_NAME, parentName).apply()
                val applied = prefs.getInt(KEY_APPLIED_VERSION, 0)
                val changed = settings.version != applied
                val needsApply = changed || !sameAsLocal(settings)
                update {
                    it.copy(
                        parentName = parentName,
                        lastSyncAt = System.currentTimeMillis(),
                        lastError = null,
                        requests = requests
                    )
                }
                if (needsApply) {
                    apply(ctx, settings)
                    prefs.edit().putInt(KEY_APPLIED_VERSION, settings.version).apply()
                    if (changed) {
                        update {
                            it.copy(
                                lastSyncMessage = "Synced with parent",
                                revision = it.revision + 1
                            )
                        }
                    }
                }
                // A parent set a new PIN for this phone. Apply it, then tell the
                // server to drop the pending PIN so it is not kept there.
                val pendingPin = data.optString("pendingPin")
                if (pendingPin.length == 6 && pendingPin.all { it.isDigit() } &&
                    com.joshc.netlock.data.PinStore.save(pendingPin)
                ) {
                    try {
                        request(ctx, "POST", "/pin/ack", headers = childHeaders(childId, secret), body = JSONObject())
                    } catch (_: Exception) {
                        // The PIN is saved. The next sync clears it on the server.
                    }
                    update {
                        it.copy(
                            lastSyncMessage = "PIN changed by a parent.",
                            revision = it.revision + 1
                        )
                    }
                }
                requestPushRegistration(ctx)
                postStatus(ctx, force = force)
                postApps(ctx)
            } catch (error: ApiError) {
                if (error.status == 401 || error.status == 404) {
                    clearStoredCredentials()
                    update {
                        it.copy(
                            childId = null,
                            linked = false,
                            parentName = null,
                            lastError = "A parent unlinked this phone.",
                            requests = emptyList(),
                            revision = it.revision + 1
                        )
                    }
                } else {
                    update { it.copy(lastError = error.message) }
                }
            } catch (error: Exception) {
                update { it.copy(lastError = error.message ?: "Could not reach the server.") }
            } finally {
                update { it.copy(isSyncing = false) }
            }
        }
    }

    /** True when the phone already matches the settings from the parent. */
    private fun sameAsLocal(settings: FamilySettings): Boolean {
        val allow = Allowlist.entries().map { AllowedSite(it.domain, it.until) }
        return settings.adultFilter == Prefs.adultFilter &&
            settings.gamblingFilter == Prefs.gamblingFilter &&
            settings.filterVpn == Prefs.wanted &&
            settings.safeSearch == Prefs.safeSearch &&
            settings.keywords == Keywords.current() &&
            settings.sites.map { it.lowercase() } == Sites.current() &&
            settings.allow.map { AllowedSite(it.domain, it.until) } == allow &&
            settings.blockedApps.toSet() == AdminManager.parentBlockedApps().toSet() &&
            settings.appLimits.associate { it.id to it.minutes } == AppRules.limits() &&
            settings.scheduleOn == AppRules.scheduleEnabled &&
            settings.scheduleStart == AppRules.scheduleStart &&
            settings.scheduleEnd == AppRules.scheduleEnd &&
            settings.scheduleApps.toSet() == AppRules.scheduleApps() &&
            settings.extraSchedules == AppRules.extraSchedules &&
            settings.parentOnly == Prefs.parentOnly &&
            settings.quietOn == Schedule.enabled &&
            settings.quietStart == Schedule.startMinute &&
            settings.quietEnd == Schedule.endMinute &&
            settings.paused == AdminManager.parentRestrictionsPaused() &&
            settings.dailyLimit == AppRules.parentDailyLimit &&
            settings.allowOtherVPN == Prefs.allowOtherVPN &&
            settings.denyRemoval == AdminManager.isUninstallBlocked() &&
            settings.denyInstalls == AdminManager.isInstallsBlocked()
    }

    private fun currentSettings(): FamilySettings {
        return FamilySettings(
            adultFilter = Prefs.adultFilter,
            gamblingFilter = Prefs.gamblingFilter,
            skinMask = Prefs.skinMask,
            filterVpn = Prefs.wanted,
            safeSearch = Prefs.safeSearch,
            sites = Sites.current(),
            allow = Allowlist.entries().map { AllowedSite(it.domain, it.until) },
            keywords = Keywords.current(),
            blockedApps = AdminManager.parentBlockedApps(),
            appsLocked = AdminManager.appsLocked(),
            appLimits = AppRules.limits().map { AppLimit(it.key, it.value) }.sortedBy { it.id },
            scheduleOn = AppRules.scheduleEnabled,
            scheduleStart = AppRules.scheduleStart,
            scheduleEnd = AppRules.scheduleEnd,
            scheduleApps = AppRules.scheduleApps().sorted(),
            extraSchedules = AppRules.extraSchedules,
            quietOn = Schedule.enabled,
            quietStart = Schedule.startMinute,
            quietEnd = Schedule.endMinute,
            paused = AdminManager.parentRestrictionsPaused(),
            dailyLimit = AppRules.parentDailyLimit,
            keepEssentials = true,
            allowOtherVPN = Prefs.allowOtherVPN,
            denyRemoval = AdminManager.isUninstallBlocked(),
            denyInstalls = AdminManager.isInstallsBlocked(),
            parentOnly = Prefs.parentOnly,
            version = 0,
            updatedAt = null
        )
    }

    /** Applies the parent's settings to this phone. */
    private fun apply(context: Context, settings: FamilySettings) {
        val oldOtherVPN = Prefs.allowOtherVPN
        val oldWanted = Prefs.wanted
        Prefs.adultFilter = settings.adultFilter
        Prefs.gamblingFilter = settings.gamblingFilter
        Prefs.skinMask = false
        Prefs.safeSearch = settings.safeSearch
        Prefs.allowOtherVPN = settings.allowOtherVPN
        Sites.replace(settings.sites)
        Allowlist.replace(settings.allow.map { Allowlist.Entry(it.domain, it.until) })
        // Extra blocked keywords from the parent phone.
        val wantedKeywords = settings.keywords.mapNotNull { Keywords.normalize(it) }.toSet()
        for (word in Keywords.current()) {
            if (word !in wantedKeywords) Keywords.remove(word)
        }
        for (word in wantedKeywords) {
            if (!Keywords.current().contains(word)) Keywords.add(word)
        }
        // Per-app daily limits from the parent phone.
        val wantedLimits = settings.appLimits.associate { it.id to it.minutes }
        for (id in AppRules.limits().keys) {
            if (!wantedLimits.containsKey(id)) AppRules.setLimit(id, null)
        }
        for ((id, minutes) in wantedLimits) {
            AppRules.setLimit(id, minutes)
        }
        AppRules.scheduleEnabled = settings.scheduleOn
        AppRules.scheduleStart = settings.scheduleStart.coerceIn(0, 1439)
        AppRules.scheduleEnd = settings.scheduleEnd.coerceIn(0, 1439)
        AppRules.setScheduleApps(settings.scheduleApps.toSet())
        AppRules.extraSchedules = settings.extraSchedules
        // The filter VPN is what filters every app on the phone.
        Prefs.wanted = settings.filterVpn
        if (settings.filterVpn && !oldWanted && !Prefs.paused && !FilterState.running.value) {
            FilterVpnService.start(context)
        } else if (!settings.filterVpn && oldWanted) {
            FilterVpnService.stop(context)
        }
        // Keep a child unlock until the parent changes the blocked app list.
        val incomingApps = settings.blockedApps.distinct()
        val previousApps = AdminManager.parentBlockedApps().toSet()
        if (incomingApps.toSet() != previousApps) {
            AdminManager.clearDismissedParentBlockedApps()
        }
        AdminManager.setParentBlockedApps(incomingApps)
        Prefs.parentOnly = settings.parentOnly
        AdminManager.setParentRestrictionsPaused(settings.paused)
        AdminManager.setUninstallBlocked(settings.denyRemoval)
        AdminManager.setInstallsBlocked(settings.denyInstalls)
        AppRules.parentDailyLimit = settings.dailyLimit
        Schedule.enabled = settings.quietOn
        Schedule.startMinute = settings.quietStart.coerceIn(0, 1439)
        Schedule.endMinute = settings.quietEnd.coerceIn(0, 1439)
        Schedule.arm(context)
        // Run the quiet-hours check now so the new window takes effect at once.
        try {
            context.sendBroadcast(
                Intent(context, ScheduleReceiver::class.java).setAction(ScheduleReceiver.ACTION_TICK)
            )
        } catch (error: Exception) {
            // The alarm still runs at the next window edge.
        }
        if (oldOtherVPN && !Prefs.allowOtherVPN && Prefs.wanted && !Prefs.paused && !FilterState.running.value) {
            FilterVpnService.start(context)
        }
        EventLog.log("family", "Settings from parent applied")
        update { it.copy(revision = it.revision + 1) }
    }

    // MARK: - Events, apps, status

    /** Tells the parent phone that something changed on this phone. Best effort.
     * `change` is an optional structured setting change ({key, value}) so the
     * parent app can apply the right change when a request is accepted. */
    fun report(kind: String, detail: String, change: JSONObject? = null) {
        val ctx = appContext ?: return
        if (!_state.value.linked) return
        val childId = _state.value.childId ?: return
        val secret = secret() ?: return
        scope.launch {
            try {
                val body = JSONObject().put("kind", kind).put("detail", detail)
                if (change != null) body.put("change", change)
                request(
                    ctx,
                    "POST",
                    "/event",
                    headers = childHeaders(childId, secret),
                    body = body
                )
            } catch (error: Exception) {
                // Best effort. The filter never depends on this.
            }
        }
    }

    private suspend fun postApps(context: Context) {
        val childId = _state.value.childId ?: return
        val secret = secret() ?: return
        val apps = AdminManager.launchableApps().map { JSONObject().put("id", it.packageName).put("name", it.label) }
        if (apps.isEmpty()) return
        val array = JSONArray(apps)
        val text = array.toString()
        if (prefs.getString(KEY_SENT_APPS, null) == text) return
        try {
            request(
                context,
                "POST",
                "/apps",
                headers = childHeaders(childId, secret),
                body = JSONObject().put("apps", array)
            )
            prefs.edit().putString(KEY_SENT_APPS, text).apply()
        } catch (error: Exception) {
            // The next sync tries again.
        }
    }

    private suspend fun postStatus(context: Context, force: Boolean) {
        val childId = _state.value.childId ?: return
        val secret = secret() ?: return
        val now = System.currentTimeMillis()
        if (!force && now - prefs.getLong(KEY_LAST_STATUS, 0L) < 30_000L) return
        prefs.edit().putLong(KEY_LAST_STATUS, now).apply()
        val payload = JSONObject()
            .put("running", FilterState.running.value)
            .put("paused", Prefs.paused || Prefs.scheduled)
            .put("revoked", Prefs.revoked || !FilterState.running.value)
            .put("pinSet", com.joshc.netlock.data.PinStore.isSet)
            .put("queries", FilterState.queries.value)
            .put("blocked", FilterState.blocked.value)
            .put("screenMinutes", if (AppRules.hasUsageAccess(context)) {
                (AppRules.totalUsedTodayMillis(context) / 60_000L).coerceIn(0L, 1440L).toInt()
            } else 0)
            .put("canary", "unknown")
            .put("appVersion", appVersion(context))
            .put("deviceName", deviceName(context))
            .put("deviceModel", Build.MODEL)
        try {
            request(context, "POST", "/status", headers = childHeaders(childId, secret), body = payload)
        } catch (error: Exception) {
            // A failed status report must never disturb the filter.
        }
    }

    private fun appVersion(context: Context): String {
        return try {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: ""
        } catch (error: Exception) {
            ""
        }
    }

    // MARK: - Site requests

    /** Asks a parent to allow a site. The answer arrives on the next sync. */
    fun requestSite(context: Context, rawDomain: String, note: String) {
        if (_state.value.isRequesting) return
        val domain = normaliseDomain(rawDomain)
        if (domain == null) {
            update { it.copy(lastError = "Enter a site name like example.com.") }
            return
        }
        val childId = _state.value.childId
        val secret = secret()
        if (childId == null || secret == null || !_state.value.linked) return
        update { it.copy(isRequesting = true, lastError = null) }
        val ctx = context.applicationContext
        scope.launch {
            try {
                val body = JSONObject().put("domain", domain).put("note", note.trim().take(140))
                val data = request(ctx, "POST", "/request", headers = childHeaders(childId, secret), body = body)
                val request = data.optJSONObject("request")?.let { SiteRequest("", "").fromJson(it) }
                update { state ->
                    state.copy(
                        isRequesting = false,
                        requests = if (request != null) listOf(request) + state.requests.filterNot { it.id == request.id } else state.requests,
                        lastError = null,
                        lastSyncMessage = if (request != null) "Request sent to a parent for ${request.domain}" else state.lastSyncMessage
                    )
                }
            } catch (error: ApiError) {
                update { it.copy(isRequesting = false, lastError = error.message) }
            } catch (error: Exception) {
                update { it.copy(isRequesting = false, lastError = "Could not send the request. Check the connection.") }
            }
        }
    }

    /** Quick request for 15 more minutes today when a daily limit is set. */
    fun requestMoreTime(context: Context) {
        if (!_state.value.linked) return
        val limit = AppRules.parentDailyLimit
        if (limit <= 0) return
        val next = minOf(720, limit + 15)
        report(
            "request",
            "Asked for 15 more minutes today.",
            JSONObject().put("key", "dailyLimit").put("value", next)
        )
        update {
            it.copy(
                lastError = null,
                lastSyncMessage = "Asked for 15 more minutes today."
            )
        }
    }

    private fun normaliseDomain(raw: String): String? {
        var name = raw.trim().lowercase()
            .removePrefix("https://")
            .removePrefix("http://")
        name = name.substringBefore('/')
        name = name.removeSuffix(".")
        if (!name.contains(".") || name.contains(" ") || name.length > 253) return null
        if (name.contains("..") || !name.all { it.isLetterOrDigit() || it == '.' || it == '-' }) return null
        return name
    }

    // MARK: - Push

    /** Stores the FCM token and sends it to the server when this phone is linked. */
    fun registerPushToken(context: Context, token: String) {
        val clean = token.trim()
        if (clean.isEmpty() || clean.length > 512) return
        if (!::prefs.isInitialized) return
        prefs.edit().putString(KEY_PUSH_TOKEN, clean).apply()
        val childId = _state.value.childId ?: return
        val secret = secret() ?: return
        if (!_state.value.linked) return
        val ctx = context.applicationContext
        scope.launch {
            try {
                request(
                    ctx,
                    "POST",
                    "/push",
                    headers = childHeaders(childId, secret),
                    body = JSONObject().put("platform", "android").put("token", clean)
                )
            } catch (error: Exception) {
                // Best effort. Push is optional; polling still works.
            }
        }
    }

    /**
     * Asks Firebase for this phone's push token. Without a google-services.json
     * the Firebase app does not start, so this quietly does nothing and the
     * link keeps working by polling.
     */
    fun requestPushRegistration(context: Context) {
        if (!::prefs.isInitialized) return
        val ctx = context.applicationContext
        try {
            if (com.google.firebase.FirebaseApp.getApps(ctx).isEmpty()) return
            com.google.firebase.messaging.FirebaseMessaging.getInstance().token
                .addOnSuccessListener { token -> registerPushToken(ctx, token) }
                .addOnFailureListener { /* Push stays off. Polling still works. */ }
        } catch (error: Throwable) {
            // Firebase classes are missing or the app is not configured.
        }
    }

    // MARK: - Unlink

    /**
     * Asks the parent to unlink this phone. The link stays until a parent
     * confirms from the parent app, so a child phone cannot silently drop off
     * the family. The saved credentials clear when /sync reports the unlink.
     */
    fun unlink(context: Context) {
        val childId = _state.value.childId
        val secret = secret()
        val ctx = context.applicationContext
        scope.launch {
            if (childId != null && secret != null) {
                try {
                    request(ctx, "POST", "/unlink", headers = childHeaders(childId, secret))
                    update {
                        it.copy(
                            lastError = null,
                            lastSyncMessage = "Unlink request sent. A parent must confirm it on the parent phone."
                        )
                    }
                } catch (error: ApiError) {
                    if (error.status == 401 || error.status == 404) {
                        clearStoredCredentials()
                        update { State(revision = it.revision + 1) }
                    } else {
                        update { it.copy(lastError = error.message) }
                    }
                } catch (error: Exception) {
                    update { it.copy(lastError = "Could not reach the server. Check the connection.") }
                }
            } else {
                clearStoredCredentials()
                update { State(revision = it.revision + 1) }
            }
        }
    }

    /** Forgets the family link on this phone without contacting the server. */
    fun resetLocal(context: Context) {
        appContext = context.applicationContext
        clearStoredCredentials()
        _state.value = State()
        initialized = true
    }

    private fun clearStoredCredentials() {
        pollJob?.cancel()
        pollJob = null
        if (::prefs.isInitialized) {
            prefs.edit()
                .remove(KEY_CHILD_ID)
                .remove(KEY_LINKED)
                .remove(KEY_PARENT_NAME)
                .remove(KEY_APPLIED_VERSION)
                .remove(KEY_CODE)
                .remove(KEY_CODE_EXPIRES)
                .remove(KEY_SENT_APPS)
                .remove(KEY_LAST_TICK)
                .remove(KEY_LAST_STATUS)
                .apply()
        }
        appContext?.let { SecretStore.remove(it, "netlock", KEY_SECRET) }
        FamilySyncReceiver.cancel(appContext)
    }

    // MARK: - Networking

    /** The child secret goes in headers, never in the URL, so it stays out of logs. */
    private fun childHeaders(childId: String, secret: String): Map<String, String> = mapOf(
        "Authorization" to "Bearer $secret",
        "X-Child-Id" to childId
    )

    /** Default server, with an optional override from the family_server_url resource. */
    private fun serverUrl(context: Context): String {
        return try {
            val raw = context.getString(R.string.family_server_url).trim()
            if (raw.startsWith("https://") || raw.startsWith("http://")) raw.trimEnd('/') else SERVER
        } catch (error: Exception) {
            SERVER
        }
    }

    private suspend fun request(
        context: Context,
        method: String,
        path: String,
        headers: Map<String, String> = emptyMap(),
        body: JSONObject? = null
    ): JSONObject = withContext(Dispatchers.IO) {
        val connection = (URL(serverUrl(context) + path).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("Accept", "application/json")
            for ((name, value) in headers) setRequestProperty(name, value)
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
        }
        try {
            if (body != null) {
                connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() } ?: ""
            val json = if (text.isBlank()) JSONObject() else try {
                JSONObject(text)
            } catch (error: Exception) {
                JSONObject()
            }
            if (status !in 200..299) {
                val message = json.optString("error").takeIf { it.isNotEmpty() }
                    ?: "The server answered with an error ($status)."
                throw ApiError(status, message)
            }
            json
        } catch (error: ApiError) {
            throw error
        } catch (error: Exception) {
            throw ApiError(0, "Could not reach the server. Check the connection.")
        } finally {
            connection.disconnect()
        }
    }

    private fun deviceName(context: Context): String {
        val custom = if (::prefs.isInitialized) {
            prefs.getString(KEY_PHONE_NAME, null)?.trim()
        } else {
            null
        }
        if (!custom.isNullOrEmpty()) return custom
        val global = try {
            Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
        } catch (error: Exception) {
            null
        }
        return global?.takeIf { it.isNotBlank() } ?: Build.MODEL.ifBlank { "Android phone" }
    }

    /** Saves the name the parent phone shows for this phone. An empty name
     *  clears it, so the system phone name is used. */
    fun setPhoneName(context: Context, raw: String) {
        val value = raw.trim().take(60)
        prefs.edit().putString(KEY_PHONE_NAME, value).apply()
        update { it.copy(phoneName = value) }
        val app = context.applicationContext
        scope.launch { postStatus(app, force = true) }
    }
}

/** Repeating alarm that syncs the family link while the app is closed. */
class FamilySyncReceiver : android.content.BroadcastReceiver() {
    companion object {
        private const val ACTION = "com.joshc.netlock.FAMILY_SYNC"
        private const val REQUEST = 4257

        fun schedule(context: Context) {
            val manager = context.getSystemService(AlarmManager::class.java) ?: return
            val pending = pendingIntent(context)
            manager.cancel(pending)
            val at = System.currentTimeMillis() + FamilyLink.SYNC_INTERVAL_MS
            try {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
            } catch (error: Exception) {
                // The next app start still syncs.
            }
        }

        fun cancel(context: Context?) {
            val ctx = context ?: return
            val manager = ctx.getSystemService(AlarmManager::class.java) ?: return
            manager.cancel(pendingIntent(ctx))
        }

        private fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context,
            REQUEST,
            Intent(context, FamilySyncReceiver::class.java).setAction(ACTION),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val pending = goAsync()
        val ctx = context.applicationContext
        try {
            FamilyLink.tick(ctx, force = true)
        } finally {
            schedule(ctx)
            pending.finish()
        }
    }
}
