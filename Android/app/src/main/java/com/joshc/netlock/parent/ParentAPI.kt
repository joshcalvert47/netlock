package com.joshc.netlock.parent

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** A site a parent allowed, with an optional end time in milliseconds. */
data class AllowedSite(val domain: String, val until: Long? = null)

/** One app with a daily time limit. */
data class ParentAppLimit(val id: String, val minutes: Int)

/** An extra time window that uses the same apps as the first schedule. */
data class ExtraSchedule(
    val id: String,
    val label: String,
    val on: Boolean = true,
    val start: Int = 15 * 60,
    val end: Int = 17 * 60
)

/** The settings a parent phone can change on one child phone. */
data class ChildSettings(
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
    val appLimits: List<ParentAppLimit> = emptyList(),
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
        val extraArray = JSONArray()
        for (item in extraSchedules) {
            extraArray.put(
                JSONObject()
                    .put("id", item.id)
                    .put("label", item.label)
                    .put("on", item.on)
                    .put("start", item.start)
                    .put("end", item.end)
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
            .put("extraSchedules", extraArray)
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

        fun fromJson(json: JSONObject): ChildSettings {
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
            val limits = ArrayList<ParentAppLimit>()
            json.optJSONArray("appLimits")?.let { array ->
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val id = item.optString("id").trim()
                    val minutes = item.optInt("minutes", 0)
                    if (id.isNotEmpty() && minutes > 0) limits.add(ParentAppLimit(id, minutes))
                }
            }
            val extraSchedules = ArrayList<ExtraSchedule>()
            json.optJSONArray("extraSchedules")?.let { array ->
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val id = item.optString("id").trim()
                    if (id.isEmpty()) continue
                    extraSchedules.add(
                        ExtraSchedule(
                            id = id,
                            label = item.optString("label").ifBlank { "Schedule" },
                            on = item.optBoolean("on", true),
                            start = item.optInt("start", 15 * 60),
                            end = item.optInt("end", 17 * 60)
                        )
                    )
                }
            }
            return ChildSettings(
                adultFilter = json.optBoolean("adultFilter", true),
                gamblingFilter = json.optBoolean("gamblingFilter", true),
                skinMask = json.optBoolean("skinMask", false),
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
                extraSchedules = extraSchedules,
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

data class InstalledApp(val id: String, val name: String)

/** A setting change carried by a change request event. */
data class ChildChange(val key: String, val value: String)

data class ChildEvent(
    val id: String,
    val kind: String,
    val detail: String,
    val at: Long,
    val decision: String? = null,
    val decidedAt: Long? = null,
    val change: ChildChange? = null
) {
    fun title(): String = when (kind) {
        "pin" -> "Wrong PIN entered"
        "setting" -> "Setting changed on the child phone"
        "tamper" -> "Protection trouble"
        "request" -> "Change request from child"
        "unlink" -> "Unlink request from child"
        "parent" -> "Settings changed by a parent"
        else -> "Child phone activity"
    }
}

/** One site request the child phone sent to the parent. */
data class SiteRequest(
    val id: String,
    val domain: String,
    val note: String,
    val state: String,
    val at: Long,
    val decidedAt: Long?,
    val until: Long?
) {
    val isOpen: Boolean get() = state == "open"
    val wasAllowed: Boolean get() = state == "allowed"
    val wasExpired: Boolean get() = state == "expired"
    val stateLabel: String
        get() = when {
            isOpen -> "Waiting for an answer"
            wasExpired -> "Expired"
            wasAllowed -> "Allowed"
            else -> "Denied"
        }
}

data class ChildStatus(
    val running: Boolean = false,
    val paused: Boolean = false,
    val revoked: Boolean = false,
    val pinSet: Boolean = false,
    val queries: Long = 0,
    val blocked: Long = 0,
    val canary: String = "unknown",
    val appVersion: String = "",
    val lastSeen: Long = 0
)

data class ReportDay(
    val date: String,
    val queries: Long = 0,
    val blocked: Long = 0,
    val requests: Long = 0,
    val events: Long = 0,
    val screenMinutes: Long = 0
)

data class ChildBackup(
    val id: String,
    val name: String,
    val at: Long,
    val settings: ChildSettings
)

data class RedeemResult(
    val extraChildren: Int,
    val totalExtraChildren: Int,
    val maxChildren: Int,
    val childCount: Int,
    val alreadyRedeemed: Boolean = false
)

data class OwnerSession(val token: String, val expiresAt: Long)

data class OwnerCode(
    val id: String,
    val extraChildren: Int,
    val note: String,
    val createdAt: Long,
    val expiresAt: Long,
    val revokedAt: Long? = null,
    val redeemedAt: Long? = null,
    val redeemedByFamilyId: String? = null,
    val status: String = "active"
)

data class OwnerTotals(
    val issued: Int = 0,
    val active: Int = 0,
    val used: Int = 0,
    val revoked: Int = 0,
    val expired: Int = 0,
    val extraChildrenIssued: Int = 0,
    val extraChildrenRedeemed: Int = 0
)

data class OwnerCodesPage(
    val codes: List<OwnerCode> = emptyList(),
    val totals: OwnerTotals = OwnerTotals()
)

data class OwnerCodeCreated(val code: String, val record: OwnerCode)

data class BackupResult(val backups: List<ChildBackup>)

data class RestoreResult(val settings: ChildSettings, val backups: List<ChildBackup>)

data class ChildRecord(
    val childId: String,
    val name: String,
    val deviceName: String = "",
    val platform: String,
    val model: String,
    val linkedAt: Long,
    val settings: ChildSettings,
    val status: ChildStatus,
    val events: List<ChildEvent>,
    val requests: List<SiteRequest> = emptyList(),
    val installedApps: List<InstalledApp>,
    val report: List<ReportDay> = emptyList(),
    val backups: List<ChildBackup> = emptyList()
)

data class ChildrenPage(
    val children: List<ChildRecord>,
    val expiresAt: Long = 0,
    val renewSoon: Boolean = false,
    val extraChildren: Int = 0,
    val maxChildren: Int = 2,
    val childCount: Int = children.size,
    val alertFilters: ParentAlertFilters = ParentAlertFilters(),
    val accountEmail: String? = null,
    val isOwner: Boolean = false
)

/** A pending invitation for another parent phone, sent by email. */
data class ParentInvite(
    val id: String,
    val email: String,
    val createdAt: Long = 0,
    val expiresAt: Long = 0
)

data class ClaimResult(
    val token: String,
    val expiresAt: Long = 0,
    val childId: String,
    val child: ChildRecord? = null,
    val children: List<ChildRecord>? = null
)

data class TokenResult(val token: String, val expiresAt: Long, val familyId: String)

/** The answer to a sign-in, email verify, or password reset. */
data class AuthResult(
    val token: String,
    val expiresAt: Long = 0,
    val familyId: String = "",
    val children: List<ChildRecord> = emptyList()
)

data class AnswerResult(val request: SiteRequest?, val settings: ChildSettings?)

class ParentApiError(
    val status: Int,
    message: String,
    val body: JSONObject? = null
) : Exception(message)

object ParentAPI {
    const val DEFAULT_BASE = "https://netlock.jcalv.workers.dev"

    /** Set from the app's server URL setting. The default is the public Worker. */
    @Volatile
    var baseUrl: String = DEFAULT_BASE

    fun configure(url: String?) {
        val cleaned = url?.trim()?.trimEnd('/').orEmpty()
        baseUrl = if (cleaned.startsWith("https://") || cleaned.startsWith("http://")) cleaned else DEFAULT_BASE
    }

    suspend fun claimCode(
        code: String,
        parentName: String,
        token: String?,
        fromChildId: String? = null
    ): ClaimResult {
        val body = JSONObject().put("code", code).put("parentName", parentName)
        if (!fromChildId.isNullOrBlank()) body.put("fromChildId", fromChildId)
        val data = send("POST", "/pair/claim", token, body)
        val children = data.optJSONArray("children")?.let(::parseChildren)
        return ClaimResult(
            token = data.optString("token").ifEmpty { token.orEmpty() },
            expiresAt = data.optLong("expiresAt", 0),
            childId = data.optString("childId"),
            child = data.optJSONObject("child")?.let { parseChild(it) },
            children = children
        )
    }

    suspend fun children(token: String): ChildrenPage {
        val data = send("GET", "/children", token, null)
        val array = data.optJSONArray("children") ?: JSONArray()
        val children = parseChildren(array)
        val extra = data.optInt("extraChildren", 0)
        return ChildrenPage(
            children = children,
            expiresAt = data.optLong("expiresAt", 0),
            renewSoon = data.optBoolean("renewSoon", false),
            extraChildren = extra,
            maxChildren = 2 + extra,
            childCount = data.optInt("childCount", children.size),
            alertFilters = ParentAlertFilters.fromJson(data.optJSONObject("alertFilters")),
            accountEmail = if (data.has("accountEmail") && !data.isNull("accountEmail")) {
                data.optString("accountEmail").takeIf { it.isNotBlank() }
            } else null,
            isOwner = data.optBoolean("isOwner", false)
        )
    }

    // MARK: - Email account

    /** Makes a new parent account. With a parent token, the account attaches to that family. */
    suspend fun signup(email: String, password: String, name: String?, token: String?) {
        val body = JSONObject().put("email", email).put("password", password)
        if (!name.isNullOrBlank()) body.put("name", name)
        send("POST", "/auth/signup", token, body)
    }

    suspend fun verifyEmail(email: String, code: String): AuthResult {
        val body = JSONObject().put("email", email).put("code", code)
        return parseAuthResult(send("POST", "/auth/verify", null, body))
    }

    suspend fun resendCode(email: String) {
        send("POST", "/auth/resend", null, JSONObject().put("email", email))
    }

    suspend fun login(email: String, password: String): AuthResult {
        val body = JSONObject().put("email", email).put("password", password)
        return parseAuthResult(send("POST", "/auth/login", null, body))
    }

    suspend fun requestReset(email: String) {
        send("POST", "/auth/reset/request", null, JSONObject().put("email", email))
    }

    suspend fun confirmReset(email: String, code: String, newPassword: String): AuthResult {
        val body = JSONObject().put("email", email).put("code", code).put("newPassword", newPassword)
        return parseAuthResult(send("POST", "/auth/reset/confirm", null, body))
    }

    // MARK: - Invite another parent by email

    suspend fun createInvite(token: String, email: String): ParentInvite {
        val data = send("POST", "/family/invite", token, JSONObject().put("email", email))
        return parseInvite(data.optJSONObject("invite") ?: JSONObject())
    }

    suspend fun invites(token: String): List<ParentInvite> {
        val data = send("GET", "/family/invites", token, null)
        val list = ArrayList<ParentInvite>()
        data.optJSONArray("invites")?.let { array ->
            for (index in 0 until array.length()) {
                array.optJSONObject(index)?.let { list.add(parseInvite(it)) }
            }
        }
        return list
    }

    suspend fun revokeInvite(token: String, id: String) {
        send("POST", "/family/invites/${android.net.Uri.encode(id)}/revoke", token, JSONObject())
    }

    private fun parseInvite(item: JSONObject): ParentInvite = ParentInvite(
        id = item.optString("id"),
        email = item.optString("email"),
        createdAt = item.optLong("createdAt", 0),
        expiresAt = item.optLong("expiresAt", 0)
    )

    private fun parseAuthResult(data: JSONObject): AuthResult = AuthResult(
        token = data.optString("token"),
        expiresAt = data.optLong("expiresAt", 0),
        familyId = data.optString("familyId"),
        children = data.optJSONArray("children")?.let(::parseChildren) ?: emptyList()
    )

    /** Redeems a one-time extra-child code for this family. */
    suspend fun redeemExtraChildCode(token: String, code: String): RedeemResult {
        val data = send("POST", "/family/redeem", token, JSONObject().put("code", code))
        val totalExtra = data.optInt("totalExtraChildren", 0)
        return RedeemResult(
            extraChildren = data.optInt("extraChildren", 0),
            totalExtraChildren = totalExtra,
            maxChildren = 2 + totalExtra,
            childCount = data.optInt("childCount", 0),
            alreadyRedeemed = data.optBoolean("alreadyRedeemed", false)
        )
    }

    // MARK: - Owner console

    suspend fun ownerLogin(password: String): OwnerSession {
        val data = send("POST", "/owner/login", null, JSONObject().put("password", password))
        return OwnerSession(
            token = data.optString("token"),
            expiresAt = data.optLong("expiresAt", 0)
        )
    }

    suspend fun ownerLogout(ownerToken: String) {
        send("POST", "/owner/logout", ownerToken, JSONObject())
    }

    suspend fun ownerCodes(ownerToken: String): OwnerCodesPage {
        val data = send("GET", "/owner/codes", ownerToken, null)
        val codes = ArrayList<OwnerCode>()
        data.optJSONArray("codes")?.let { array ->
            for (index in 0 until array.length()) {
                array.optJSONObject(index)?.let { codes.add(parseOwnerCode(it)) }
            }
        }
        val totalsJson = data.optJSONObject("totals") ?: JSONObject()
        return OwnerCodesPage(
            codes = codes,
            totals = OwnerTotals(
                issued = totalsJson.optInt("issued", 0),
                active = totalsJson.optInt("active", 0),
                used = totalsJson.optInt("used", 0),
                revoked = totalsJson.optInt("revoked", 0),
                expired = totalsJson.optInt("expired", 0),
                extraChildrenIssued = totalsJson.optInt("extraChildrenIssued", 0),
                extraChildrenRedeemed = totalsJson.optInt("extraChildrenRedeemed", 0)
            )
        )
    }

    suspend fun ownerCreateCode(
        ownerToken: String,
        extraChildren: Int,
        expiresInDays: Int,
        note: String
    ): OwnerCodeCreated {
        val body = JSONObject()
            .put("extraChildren", extraChildren)
            .put("expiresInDays", expiresInDays)
            .put("note", note)
        val data = send("POST", "/owner/codes", ownerToken, body)
        return OwnerCodeCreated(
            code = data.optString("code"),
            record = parseOwnerCode(data.optJSONObject("record") ?: JSONObject())
        )
    }

    suspend fun ownerRevokeCode(ownerToken: String, id: String): OwnerCode {
        val data = send("POST", "/owner/codes/${android.net.Uri.encode(id)}/revoke", ownerToken, JSONObject())
        return parseOwnerCode(data.optJSONObject("record") ?: JSONObject())
    }

    suspend fun updateSettings(
        token: String,
        childId: String,
        settings: ChildSettings,
        quiet: Boolean = false
    ): ChildSettings {
        val body = settings.toJson()
        if (quiet) body.put("quiet", true)
        val data = send("POST", "/child/$childId/settings", token, body)
        return ChildSettings.fromJson(data.optJSONObject("settings") ?: JSONObject())
    }

    /** Accepts or declines a change request event the child phone sent. */
    suspend fun answerEventRequest(token: String, childId: String, eventId: String, allow: Boolean): ChildEvent {
        val body = JSONObject().put("eventId", eventId).put("allow", allow)
        val data = send("POST", "/child/$childId/event-request", token, body)
        return parseEvent(data.optJSONObject("event") ?: JSONObject())
    }

    suspend fun rename(token: String, childId: String, name: String): String {
        val data = send("POST", "/child/$childId/name", token, JSONObject().put("name", name))
        return data.optString("name").ifEmpty { name }
    }

    /** Sets a new parent PIN on the child phone. The child phone applies it on
     * its next sync and then tells the server to forget the pending PIN. */
    suspend fun setChildPin(token: String, childId: String, pin: String) {
        send("POST", "/child/$childId/pin", token, JSONObject().put("pin", pin))
    }

    suspend fun unlink(token: String, childId: String) {
        send("POST", "/child/$childId/unlink", token, null)
    }

    /** Answers a site request from the child phone. */
    suspend fun answerRequest(
        token: String,
        childId: String,
        requestId: String,
        allow: Boolean,
        minutes: Long?
    ): AnswerResult {
        val body = JSONObject().put("id", requestId).put("allow", allow)
        if (minutes != null) body.put("minutes", minutes) else body.put("minutes", JSONObject.NULL)
        val data = send("POST", "/child/$childId/request", token, body)
        return AnswerResult(
            request = data.optJSONObject("request")?.let(::parseRequest),
            settings = data.optJSONObject("settings")?.let { ChildSettings.fromJson(it) }
        )
    }

    suspend fun registerPush(token: String, pushToken: String) {
        send("POST", "/parent/push", token, JSONObject().put("platform", "android").put("token", pushToken))
    }

    suspend fun removePush(token: String) {
        send("DELETE", "/parent/push", token, null)
    }

    suspend fun refreshToken(token: String): TokenResult {
        val data = send("POST", "/parent/refresh", token, JSONObject())
        return TokenResult(
            token = data.optString("token"),
            expiresAt = data.optLong("expiresAt", 0),
            familyId = data.optString("familyId")
        )
    }

    suspend fun revoke(token: String) {
        send("POST", "/parent/revoke", token, JSONObject())
    }

    suspend fun resetOtherParents(token: String): Int {
        val data = send("POST", "/family/reset-parents", token, JSONObject())
        return data.optInt("removed", 0)
    }

    suspend fun saveAlertFilters(token: String, filters: ParentAlertFilters): ParentAlertFilters {
        val data = send("POST", "/parent/alerts", token, JSONObject().put("filters", filters.toJson()))
        return ParentAlertFilters.fromJson(data.optJSONObject("filters"))
    }

    suspend fun backupSettings(token: String, childId: String, name: String): BackupResult {
        val data = send("POST", "/child/$childId/backup", token, JSONObject().put("name", name))
        return BackupResult(parseBackups(data.optJSONArray("backups")))
    }

    suspend fun restoreSettings(token: String, childId: String, backupId: String): RestoreResult {
        val data = send("POST", "/child/$childId/restore", token, JSONObject().put("backupId", backupId))
        return RestoreResult(
            settings = ChildSettings.fromJson(data.optJSONObject("settings") ?: JSONObject()),
            backups = parseBackups(data.optJSONArray("backups"))
        )
    }

    suspend fun deleteFamily(token: String) {
        send("POST", "/family/delete", token, JSONObject())
    }

    private fun parseChildren(array: JSONArray): List<ChildRecord> = buildList {
        for (index in 0 until array.length()) {
            array.optJSONObject(index)?.let { add(parseChild(it)) }
        }
    }

    private fun optionalLong(item: JSONObject, name: String): Long? =
        if (item.has(name) && !item.isNull(name)) item.optLong(name) else null

    private fun parseOwnerCode(item: JSONObject): OwnerCode = OwnerCode(
        id = item.optString("id"),
        extraChildren = item.optInt("extraChildren", 0),
        note = item.optString("note"),
        createdAt = item.optLong("createdAt", 0),
        expiresAt = item.optLong("expiresAt", 0),
        revokedAt = optionalLong(item, "revokedAt"),
        redeemedAt = optionalLong(item, "redeemedAt"),
        redeemedByFamilyId = if (item.has("redeemedByFamilyId") && !item.isNull("redeemedByFamilyId")) {
            item.optString("redeemedByFamilyId").takeIf { it.isNotBlank() }
        } else null,
        status = item.optString("status").ifBlank { "active" }
    )

    private fun parseReport(array: JSONArray?): List<ReportDay> {
        if (array == null) return emptyList()
        val out = ArrayList<ReportDay>()
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            out.add(
                ReportDay(
                    date = item.optString("date"),
                    queries = item.optLong("queries", 0),
                    blocked = item.optLong("blocked", 0),
                    requests = item.optLong("requests", 0),
                    events = item.optLong("events", 0),
                    screenMinutes = item.optLong("screenMinutes", 0)
                )
            )
        }
        return out
    }

    private fun parseBackups(array: JSONArray?): List<ChildBackup> {
        if (array == null) return emptyList()
        val out = ArrayList<ChildBackup>()
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            val id = item.optString("id")
            if (id.isEmpty()) continue
            out.add(
                ChildBackup(
                    id = id,
                    name = item.optString("name").ifBlank { "Backup" },
                    at = item.optLong("at"),
                    settings = ChildSettings.fromJson(item.optJSONObject("settings") ?: JSONObject())
                )
            )
        }
        return out
    }

    /** Parses the children saved on this phone for offline use. */
    fun parseCachedChildren(text: String?): List<ChildRecord> {
        if (text.isNullOrBlank()) return emptyList()
        return try {
            parseChildren(JSONArray(text))
        } catch (_: Exception) {
            emptyList()
        }
    }

    /** Encodes the children list as JSON for the offline cache. */
    fun encodeChildren(children: List<ChildRecord>): String {
        val array = JSONArray()
        for (child in children) {
            val status = JSONObject()
                .put("running", child.status.running)
                .put("paused", child.status.paused)
                .put("revoked", child.status.revoked)
                .put("pinSet", child.status.pinSet)
                .put("queries", child.status.queries)
                .put("blocked", child.status.blocked)
                .put("canary", child.status.canary)
                .put("appVersion", child.status.appVersion)
                .put("lastSeen", child.status.lastSeen)
            val events = JSONArray()
            for (event in child.events) {
                val item = JSONObject()
                    .put("id", event.id)
                    .put("kind", event.kind)
                    .put("detail", event.detail)
                    .put("at", event.at)
                event.decision?.let { item.put("decision", it) }
                event.decidedAt?.let { item.put("decidedAt", it) }
                event.change?.let { change ->
                    val value: Any = when (change.value) {
                        "true" -> true
                        "false" -> false
                        else -> change.value.toLongOrNull() ?: change.value
                    }
                    item.put("change", JSONObject().put("key", change.key).put("value", value))
                }
                events.put(item)
            }
            val requests = JSONArray()
            for (request in child.requests) {
                val item = JSONObject()
                    .put("id", request.id)
                    .put("domain", request.domain)
                    .put("note", request.note)
                    .put("state", request.state)
                    .put("at", request.at)
                if (request.decidedAt != null) item.put("decidedAt", request.decidedAt) else item.put("decidedAt", JSONObject.NULL)
                if (request.until != null) item.put("until", request.until) else item.put("until", JSONObject.NULL)
                requests.put(item)
            }
            val apps = JSONArray()
            for (app in child.installedApps) {
                apps.put(JSONObject().put("id", app.id).put("name", app.name))
            }
            array.put(
                JSONObject()
                    .put("childId", child.childId)
                    .put("name", child.name)
                    .put("deviceName", child.deviceName)
                    .put("platform", child.platform)
                    .put("model", child.model)
                    .put("linkedAt", child.linkedAt)
                    .put("settings", child.settings.toJson())
                    .put("status", status)
                    .put("events", events)
                    .put("requests", requests)
                    .put("installedApps", apps)
            )
        }
        return array.toString()
    }

    private fun parseRequest(item: JSONObject): SiteRequest = SiteRequest(
        id = item.optString("id"),
        domain = item.optString("domain"),
        note = item.optString("note"),
        state = item.optString("state").ifEmpty { "open" },
        at = item.optLong("at"),
        decidedAt = if (item.has("decidedAt") && !item.isNull("decidedAt")) item.optLong("decidedAt") else null,
        until = if (item.has("until") && !item.isNull("until")) item.optLong("until").takeIf { it > 0 } else null
    )

    private fun parseEvent(item: JSONObject): ChildEvent {
        val at = item.optLong("at")
        val changeJson = item.optJSONObject("change")
        val change = if (changeJson != null) {
            val key = changeJson.optString("key")
            if (key.isBlank()) null else ChildChange(key, primitiveText(changeJson.opt("value")))
        } else null
        return ChildEvent(
            id = item.optString("id").ifEmpty { "${item.optString("kind")}-$at-${item.optString("detail").hashCode()}" },
            kind = item.optString("kind"),
            detail = item.optString("detail"),
            at = at,
            decision = item.optString("decision").takeIf { it.isNotBlank() },
            decidedAt = if (item.has("decidedAt") && !item.isNull("decidedAt")) item.optLong("decidedAt") else null,
            change = change
        )
    }

    private fun primitiveText(raw: Any?): String = when (raw) {
        null, JSONObject.NULL -> ""
        is String -> raw
        is Boolean, is Number -> raw.toString()
        else -> raw.toString()
    }

    private fun parseChild(json: JSONObject): ChildRecord {
        val statusJson = json.optJSONObject("status") ?: JSONObject()
        val events = ArrayList<ChildEvent>()
        json.optJSONArray("events")?.let { array ->
            for (index in 0 until array.length()) {
                val item = array.optJSONObject(index) ?: continue
                events.add(parseEvent(item))
            }
        }
        val requests = ArrayList<SiteRequest>()
        json.optJSONArray("requests")?.let { array ->
            for (index in 0 until array.length()) {
                array.optJSONObject(index)?.let { requests.add(parseRequest(it)) }
            }
        }
        val apps = ArrayList<InstalledApp>()
        json.optJSONArray("installedApps")?.let { array ->
            for (index in 0 until array.length()) {
                val item = array.optJSONObject(index) ?: continue
                val id = item.optString("id")
                if (id.isNotEmpty()) apps.add(InstalledApp(id, item.optString("name").ifEmpty { id }))
            }
        }
        return ChildRecord(
            childId = json.optString("childId"),
            name = json.optString("name").ifEmpty { "Child phone" },
            deviceName = json.optString("deviceName"),
            platform = json.optString("platform").ifEmpty { "unknown" },
            model = json.optString("model"),
            linkedAt = json.optLong("linkedAt"),
            settings = ChildSettings.fromJson(json.optJSONObject("settings") ?: JSONObject()),
            status = ChildStatus(
                running = statusJson.optBoolean("running", false),
                paused = statusJson.optBoolean("paused", false),
                revoked = statusJson.optBoolean("revoked", false),
                pinSet = statusJson.optBoolean("pinSet", false),
                queries = statusJson.optLong("queries", 0),
                blocked = statusJson.optLong("blocked", 0),
                canary = statusJson.optString("canary").ifEmpty { "unknown" },
                appVersion = statusJson.optString("appVersion"),
                lastSeen = statusJson.optLong("lastSeen", 0)
            ),
            events = events,
            requests = requests,
            installedApps = apps,
            report = parseReport(json.optJSONArray("report")),
            backups = parseBackups(json.optJSONArray("backups"))
        )
    }

    private suspend fun send(
        method: String,
        path: String,
        token: String?,
        body: JSONObject?
    ): JSONObject = withContext(Dispatchers.IO) {
        val connection = (URL(baseUrl + path).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("Accept", "application/json")
            if (token != null) setRequestProperty("Authorization", "Bearer $token")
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
                throw ParentApiError(status, message, json)
            }
            json
        } catch (error: ParentApiError) {
            throw error
        } catch (error: Exception) {
            throw ParentApiError(0, "Could not reach the server. Check the connection.")
        } finally {
            connection.disconnect()
        }
    }
}
