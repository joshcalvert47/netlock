package com.joshc.netlock.family

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.provider.Settings
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.data.Allowlist
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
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
import java.net.URLEncoder

/** A site the parent allowed, with an optional end time in milliseconds. */
data class AllowedSite(val domain: String, val until: Long? = null)

/** The settings a parent phone can change on this phone. */
data class FamilySettings(
    val adultFilter: Boolean = true,
    val skinMask: Boolean = false,
    val sites: List<String> = emptyList(),
    val allow: List<AllowedSite> = emptyList(),
    val blockedApps: List<String> = emptyList(),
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
        return JSONObject()
            .put("adultFilter", adultFilter)
            .put("skinMask", skinMask)
            .put("sites", JSONArray(sites))
            .put("allow", allowArray)
            .put("blockedApps", JSONArray(blockedApps))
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
        fun fromJson(json: JSONObject): FamilySettings {
            val sites = ArrayList<String>()
            json.optJSONArray("sites")?.let { array ->
                for (index in 0 until array.length()) {
                    array.optString(index).takeIf { it.isNotBlank() }?.let(sites::add)
                }
            }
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
            val blocked = ArrayList<String>()
            json.optJSONArray("blockedApps")?.let { array ->
                for (index in 0 until array.length()) {
                    array.optString(index).takeIf { it.isNotBlank() }?.let(blocked::add)
                }
            }
            return FamilySettings(
                adultFilter = json.optBoolean("adultFilter", true),
                skinMask = false,
                sites = sites,
                allow = allow,
                blockedApps = blocked,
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
        val linkCode: String? = null,
        val codeExpiresAt: Long = 0L,
        val lastSyncAt: Long = 0L,
        val lastSyncMessage: String? = null,
        val lastError: String? = null,
        val isPairing: Boolean = false,
        val isSyncing: Boolean = false,
        /** Changes each time settings from the parent are applied, so UI refreshes. */
        val revision: Int = 0
    )

    class ApiError(val status: Int, message: String) : Exception(message)

    private const val KEY_CHILD_ID = "familyChildId"
    private const val KEY_SECRET = "familySecret"
    private const val KEY_LINKED = "familyLinked"
    private const val KEY_PARENT_NAME = "familyParentName"
    private const val KEY_APPLIED_VERSION = "familyAppliedVersion"
    private const val KEY_CODE = "familyLinkCode"
    private const val KEY_CODE_EXPIRES = "familyCodeExpiresAt"
    private const val KEY_SENT_APPS = "familySentApps"
    private const val KEY_LAST_TICK = "familyLastTick"
    private const val KEY_LAST_STATUS = "familyLastStatus"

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
            linkCode = prefs.getString(KEY_CODE, null),
            codeExpiresAt = prefs.getLong(KEY_CODE_EXPIRES, 0L)
        )
        initialized = true
        if (_state.value.linked) {
            FamilySyncReceiver.schedule(context)
        }
    }

    private fun update(change: (State) -> State) {
        _state.value = change(_state.value)
    }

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
                    .putString(KEY_SECRET, secret)
                    .putBoolean(KEY_LINKED, false)
                    .remove(KEY_PARENT_NAME)
                    .putInt(KEY_APPLIED_VERSION, 0)
                    .putString(KEY_CODE, code)
                    .putLong(KEY_CODE_EXPIRES, expiresAt)
                    .apply()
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
                update { it.copy(isPairing = false, lastError = error.message ?: "Could not reach the family server.") }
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
        val secret = prefs.getString(KEY_SECRET, null) ?: return false
        val expiresAt = _state.value.codeExpiresAt
        if (expiresAt > 0 && expiresAt <= System.currentTimeMillis()) {
            update { it.copy(lastError = "The code expired. Tap Get Link Code to get a new one.") }
            pollJob = null
            cancelPairing()
            return false
        }
        return try {
            val data = request(context, "GET", "/sync", query = childQuery(childId, secret))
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
                        lastSyncMessage = "Linked and synced with parent"
                    )
                }
                apply(context, settings)
                FamilySyncReceiver.schedule(context)
                postStatus(context, force = true)
                postApps(context)
                false
            } else {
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
            update { it.copy(lastError = error.message ?: "Could not reach the family server.") }
            true
        }
    }

    // MARK: - Sync

    /** Pulls settings and pushes status. Called by the UI, on start and by the alarm. */
    fun tick(context: Context, force: Boolean = false) {
        if (!initialized) return
        val current = _state.value
        if (current.childId == null || prefs.getString(KEY_SECRET, null) == null) return
        if (!current.linked) {
            if (current.linkCode != null && pollJob?.isActive != true) startPolling(context)
            return
        }
        val now = System.currentTimeMillis()
        if (!force) {
            val last = prefs.getLong(KEY_LAST_TICK, 0L)
            if (now - last < 10_000L) return
        }
        prefs.edit().putLong(KEY_LAST_TICK, now).apply()
        if (current.isSyncing) return
        update { it.copy(isSyncing = true) }
        val ctx = context.applicationContext
        scope.launch {
            try {
                val childId = _state.value.childId ?: return@launch
                val secret = prefs.getString(KEY_SECRET, null) ?: return@launch
                val data = request(ctx, "GET", "/sync", query = childQuery(childId, secret))
                if (!data.optBoolean("linked", false)) {
                    clearStoredCredentials()
                    update {
                        it.copy(
                            childId = null,
                            linked = false,
                            parentName = null,
                            lastError = "A parent unlinked this phone.",
                            isSyncing = false,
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
                        lastError = null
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
                            revision = it.revision + 1
                        )
                    }
                } else {
                    update { it.copy(lastError = error.message) }
                }
            } catch (error: Exception) {
                update { it.copy(lastError = error.message ?: "Could not reach the family server.") }
            } finally {
                update { it.copy(isSyncing = false) }
            }
        }
    }

    /** True when the phone already matches the settings from the parent. */
    private fun sameAsLocal(settings: FamilySettings): Boolean {
        val allow = Allowlist.entries().map { AllowedSite(it.domain, it.until) }
        return settings.adultFilter == Prefs.adultFilter &&
            settings.sites.map { it.lowercase() } == Sites.current() &&
            settings.allow.map { AllowedSite(it.domain, it.until) } == allow &&
            settings.blockedApps.toSet() == AdminManager.parentBlockedApps().toSet() &&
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
            skinMask = Prefs.skinMask,
            sites = Sites.current(),
            allow = Allowlist.entries().map { AllowedSite(it.domain, it.until) },
            blockedApps = AdminManager.parentBlockedApps(),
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
        Prefs.adultFilter = settings.adultFilter
        Prefs.skinMask = false
        Prefs.allowOtherVPN = settings.allowOtherVPN
        Sites.replace(settings.sites)
        Allowlist.replace(settings.allow.map { Allowlist.Entry(it.domain, it.until) })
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

    /** Tells the parent phone that something changed on this phone. Best effort. */
    fun report(kind: String, detail: String) {
        val ctx = appContext ?: return
        if (!_state.value.linked) return
        val childId = _state.value.childId ?: return
        val secret = prefs.getString(KEY_SECRET, null) ?: return
        scope.launch {
            try {
                request(
                    ctx,
                    "POST",
                    "/event",
                    query = childQuery(childId, secret),
                    body = JSONObject().put("kind", kind).put("detail", detail)
                )
            } catch (error: Exception) {
                // Best effort. The filter never depends on this.
            }
        }
    }

    private suspend fun postApps(context: Context) {
        val childId = _state.value.childId ?: return
        val secret = prefs.getString(KEY_SECRET, null) ?: return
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
                query = childQuery(childId, secret),
                body = JSONObject().put("apps", array)
            )
            prefs.edit().putString(KEY_SENT_APPS, text).apply()
        } catch (error: Exception) {
            // The next sync tries again.
        }
    }

    private suspend fun postStatus(context: Context, force: Boolean) {
        val childId = _state.value.childId ?: return
        val secret = prefs.getString(KEY_SECRET, null) ?: return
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
            .put("canary", "unknown")
            .put("appVersion", appVersion(context))
        try {
            request(context, "POST", "/status", query = childQuery(childId, secret), body = payload)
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

    // MARK: - Unlink

    fun unlink(context: Context) {
        val childId = _state.value.childId
        val secret = prefs.getString(KEY_SECRET, null)
        scope.launch {
            if (childId != null && secret != null) {
                try {
                    request(context, "POST", "/unlink", query = childQuery(childId, secret))
                } catch (error: Exception) {
                    // Best effort. Clear this phone either way.
                }
            }
        }
        clearStoredCredentials()
        update {
            State(revision = it.revision + 1)
        }
    }

    private fun clearStoredCredentials() {
        pollJob?.cancel()
        pollJob = null
        if (::prefs.isInitialized) {
            prefs.edit()
                .remove(KEY_CHILD_ID)
                .remove(KEY_SECRET)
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
        FamilySyncReceiver.cancel(appContext)
    }

    // MARK: - Networking

    private fun childQuery(childId: String, secret: String): String {
        val id = URLEncoder.encode(childId, "UTF-8")
        val key = URLEncoder.encode(secret, "UTF-8")
        return "childId=$id&secret=$key"
    }

    private suspend fun request(
        context: Context,
        method: String,
        path: String,
        query: String? = null,
        body: JSONObject? = null
    ): JSONObject = withContext(Dispatchers.IO) {
        var url = SERVER + path
        if (!query.isNullOrEmpty()) url += "?$query"
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("Accept", "application/json")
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
                    ?: "The family server answered with an error ($status)."
                throw ApiError(status, message)
            }
            json
        } catch (error: ApiError) {
            throw error
        } catch (error: Exception) {
            throw ApiError(0, "Could not reach the family server. Check the connection.")
        } finally {
            connection.disconnect()
        }
    }

    private fun deviceName(context: Context): String {
        val global = try {
            Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
        } catch (error: Exception) {
            null
        }
        return global?.takeIf { it.isNotBlank() } ?: Build.MODEL.ifBlank { "Android phone" }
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
