package com.joshc.netlock.data

import android.Manifest
import android.app.AppOpsManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/**
 * Per-app daily limits and the schedule that blocks chosen apps. Both are
 * enforced by the App lock service (`AppLockService`): it sends the phone home
 * when a limited app has used its minutes, or when the schedule window is open.
 *
 * Daily limits need Usage access (`android.permission.PACKAGE_USAGE_STATS`),
 * which the parent grants in system Settings. The schedule needs no extra
 * permission.
 */
object AppRules {
    private const val KEY_LIMITS = "appLimitMinutes"
    private const val KEY_SCHEDULE_ON = "appScheduleOn"
    private const val KEY_SCHEDULE_START = "appScheduleStart"
    private const val KEY_SCHEDULE_END = "appScheduleEnd"
    private const val KEY_SCHEDULE_APPS = "appScheduleApps"
    private const val KEY_EXTRA_SCHEDULES = "appExtraSchedules"
    private const val KEY_DAILY_GOAL = "dailyGoalMinutes"

    const val STEP = 15
    const val MIN_DAILY_GOAL = 30
    const val MAX_DAILY_GOAL = 360
    const val DEFAULT_DAILY_GOAL = 120
    const val DEFAULT_MINUTES = 60
    const val MIN_MINUTES = 15
    const val MAX_MINUTES = 720

    private var context: Context? = null
    private lateinit var prefs: SharedPreferences

    @Volatile
    private var cachedLimits: Map<String, Int>? = null

    /** Last usage lookup per package: package to (checked at, used millis). */
    private val usageCache = HashMap<String, Pair<Long, Long>>()

    fun init(context: Context) {
        this.context = context.applicationContext
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        cachedLimits = null
        usageCache.clear()
    }

    // MARK: - Daily limits

    /** Package name to minutes allowed each day. */
    fun limits(): Map<String, Int> {
        cachedLimits?.let { return it }
        if (!::prefs.isInitialized) return emptyMap()
        val raw = prefs.getString(KEY_LIMITS, "{}") ?: "{}"
        val parsed = try {
            val json = JSONObject(raw)
            buildMap {
                for (key in json.keys()) {
                    val minutes = json.optInt(key, 0)
                    if (minutes > 0) put(key, minutes)
                }
            }
        } catch (error: Exception) {
            emptyMap()
        }
        cachedLimits = parsed
        return parsed
    }

    /** Sets a limit, or removes it when `minutes` is null. */
    fun setLimit(packageName: String, minutes: Int?) {
        val current = limits().toMutableMap()
        if (minutes == null) {
            current.remove(packageName)
        } else {
            current[packageName] = minutes.coerceIn(MIN_MINUTES, MAX_MINUTES)
        }
        val json = JSONObject()
        for ((pkg, value) in current) json.put(pkg, value)
        prefs.edit().putString(KEY_LIMITS, json.toString()).apply()
        cachedLimits = current
        synchronized(usageCache) { usageCache.remove(packageName) }
    }

    // MARK: - Schedule

    var scheduleEnabled: Boolean
        get() = ::prefs.isInitialized && prefs.getBoolean(KEY_SCHEDULE_ON, false)
        set(value) = prefs.edit().putBoolean(KEY_SCHEDULE_ON, value).apply()

    /** Minutes from midnight, 0 to 1439. Default 21:00. */
    var scheduleStart: Int
        get() = if (::prefs.isInitialized) prefs.getInt(KEY_SCHEDULE_START, 21 * 60) else 21 * 60
        set(value) = prefs.edit().putInt(KEY_SCHEDULE_START, value.coerceIn(0, 1439)).apply()

    /** Minutes from midnight, 0 to 1439. Default 07:00. */
    var scheduleEnd: Int
        get() = if (::prefs.isInitialized) prefs.getInt(KEY_SCHEDULE_END, 7 * 60) else 7 * 60
        set(value) = prefs.edit().putInt(KEY_SCHEDULE_END, value.coerceIn(0, 1439)).apply()

    fun scheduleApps(): Set<String> {
        if (!::prefs.isInitialized) return emptySet()
        val raw = prefs.getString(KEY_SCHEDULE_APPS, "[]") ?: "[]"
        return try {
            val array = JSONArray(raw)
            buildSet {
                for (index in 0 until array.length()) {
                    array.optString(index).takeIf { it.isNotEmpty() }?.let(::add)
                }
            }
        } catch (error: Exception) {
            emptySet()
        }
    }

    fun setScheduleApps(apps: Set<String>) {
        prefs.edit().putString(KEY_SCHEDULE_APPS, JSONArray(apps.toList()).toString()).apply()
    }

    /** A second schedule window. It uses the same scheduleApps as the first. */
    data class ExtraSchedule(
        val id: String,
        val label: String,
        val on: Boolean,
        val start: Int,
        val end: Int
    )

    var extraSchedules: List<ExtraSchedule>
        get() {
            if (!::prefs.isInitialized) return emptyList()
            val raw = prefs.getString(KEY_EXTRA_SCHEDULES, "[]") ?: "[]"
            return try {
                val array = JSONArray(raw)
                buildList {
                    for (index in 0 until array.length()) {
                        val item = array.optJSONObject(index) ?: continue
                        val id = item.optString("id").ifEmpty { "extra-$index" }
                        add(
                            ExtraSchedule(
                                id = id,
                                label = item.optString("label").ifEmpty { "Schedule" },
                                on = item.optBoolean("on", true),
                                start = item.optInt("start", 15 * 60).coerceIn(0, 1439),
                                end = item.optInt("end", 17 * 60).coerceIn(0, 1439)
                            )
                        )
                    }
                }
            } catch (error: Exception) {
                emptyList()
            }
        }
        set(value) {
            val array = JSONArray()
            for (entry in value.take(5)) {
                array.put(
                    JSONObject()
                        .put("id", entry.id.take(24))
                        .put("label", entry.label.take(40))
                        .put("on", entry.on)
                        .put("start", entry.start.coerceIn(0, 1439))
                        .put("end", entry.end.coerceIn(0, 1439))
                )
            }
            prefs.edit().putString(KEY_EXTRA_SCHEDULES, array.toString()).apply()
        }

    /** Child-local daily screen-time goal in minutes. */
    var dailyGoalMinutes: Int
        get() = if (::prefs.isInitialized) {
            prefs.getInt(KEY_DAILY_GOAL, DEFAULT_DAILY_GOAL).coerceIn(MIN_DAILY_GOAL, MAX_DAILY_GOAL)
        } else {
            DEFAULT_DAILY_GOAL
        }
        set(value) = prefs.edit().putInt(KEY_DAILY_GOAL, value.coerceIn(MIN_DAILY_GOAL, MAX_DAILY_GOAL)).apply()

    private fun inWindow(start: Int, end: Int, minute: Int): Boolean {
        if (start == end) return false
        return if (start < end) {
            minute >= start && minute < end
        } else {
            minute >= start || minute < end
        }
    }

    /** True during any schedule window, including a window past midnight. */
    fun inSchedule(now: Long = System.currentTimeMillis()): Boolean {
        val calendar = Calendar.getInstance().apply { timeInMillis = now }
        val minute = calendar.get(Calendar.HOUR_OF_DAY) * 60 + calendar.get(Calendar.MINUTE)
        if (scheduleEnabled && inWindow(scheduleStart, scheduleEnd, minute)) return true
        return extraSchedules.any { it.on && inWindow(it.start, it.end, minute) }
    }

    /** True when an app should be blocked right now by a limit or the schedule. */
    fun blocked(context: Context, packageName: String): Boolean {
        if (packageName == context.packageName) return false
        if (inSchedule() && packageName in scheduleApps()) return true
        val limit = limits()[packageName] ?: return false
        return usedTodayMillis(context, packageName) >= limit * 60_000L
    }

    // MARK: - Parent daily limit

    /** Whole-device daily limit in minutes from the parent phone. 0 is off. */
    var parentDailyLimit: Int
        get() = if (::prefs.isInitialized) prefs.getInt("parentDailyLimit", 0) else 0
        set(value) = prefs.edit().putInt("parentDailyLimit", value.coerceIn(0, 720)).apply()

    /** True when the parent's whole-device limit has been used up today. */
    fun parentDailyLimitReached(context: Context): Boolean {
        val limit = parentDailyLimit
        if (limit <= 0) return false
        return totalUsedTodayMillis(context) >= limit * 60_000L
    }

    /** Foreground time today for every app except Netlock, in milliseconds. */
    fun totalUsedTodayMillis(context: Context): Long {
        if (!hasUsageAccess(context)) return 0
        val now = System.currentTimeMillis()
        synchronized(usageCache) {
            usageCache["__total__"]?.let { (at, used) ->
                if (now - at < 2_000L) return used
            }
        }
        val manager = context.getSystemService(UsageStatsManager::class.java) ?: return 0
        val calendar = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val start = calendar.timeInMillis
        val stats = try {
            manager.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, start, now)
        } catch (error: Exception) {
            null
        } ?: return 0
        val own = context.packageName
        val byPackage = stats
            .filter { it.lastTimeStamp >= start && it.packageName != own }
            .groupBy { it.packageName }
        var total = 0L
        for (entries in byPackage.values) {
            for (entry in entries) total += entry.totalTimeInForeground
        }
        synchronized(usageCache) { usageCache["__total__"] = now to total }
        return total
    }

    // MARK: - Usage access

    fun hasUsageAccess(context: Context): Boolean {
        val appOps = context.getSystemService(AppOpsManager::class.java) ?: return false
        val mode = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName
                )
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(),
                    context.packageName
                )
            }
        } catch (error: Exception) {
            AppOpsManager.MODE_ERRORED
        }
        if (mode == AppOpsManager.MODE_ALLOWED) return true
        if (mode == AppOpsManager.MODE_DEFAULT) {
            return context.checkSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) ==
                PackageManager.PERMISSION_GRANTED
        }
        return false
    }

    /**
     * Foreground time today for one app, in milliseconds. Zero without access.
     * Called from accessibility events, so the answer is kept for two seconds.
     */
    fun usedTodayMillis(context: Context, packageName: String): Long {
        if (!hasUsageAccess(context)) return 0
        val now = System.currentTimeMillis()
        synchronized(usageCache) {
            usageCache[packageName]?.let { (at, used) ->
                if (now - at < 2_000L) return used
            }
        }
        val used = queryUsedToday(context, packageName)
        synchronized(usageCache) { usageCache[packageName] = now to used }
        return used
    }

    private fun queryUsedToday(context: Context, packageName: String): Long {
        val manager = context.getSystemService(UsageStatsManager::class.java) ?: return 0
        val calendar = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val start = calendar.timeInMillis
        val end = System.currentTimeMillis()
        val stats = try {
            manager.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, start, end)
        } catch (error: Exception) {
            null
        } ?: return 0
        return stats
            .filter { it.packageName == packageName && it.lastTimeStamp >= start }
            .sumOf { it.totalTimeInForeground }
    }

    fun usageAccessIntent(): Intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)

    /** One app's foreground time today, for the usage report. */
    data class UsedApp(val packageName: String, val label: String, val millis: Long)

    /**
     * The apps used most today, from Usage access. Empty without access. The
     * system reports foreground time in one bucket per app for the day.
     */
    fun topUsedApps(context: Context, limit: Int = 5): List<UsedApp> {
        if (!hasUsageAccess(context)) return emptyList()
        val manager = context.getSystemService(UsageStatsManager::class.java) ?: return emptyList()
        val calendar = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val start = calendar.timeInMillis
        val end = System.currentTimeMillis()
        val stats = try {
            manager.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, start, end)
        } catch (error: Exception) {
            null
        } ?: return emptyList()
        val own = context.packageName
        val packageManager = context.packageManager
        return stats
            .asSequence()
            .filter { it.lastTimeStamp >= start && it.totalTimeInForeground > 0 && it.packageName != own }
            .groupBy { it.packageName }
            .map { (pkg, entries) -> pkg to entries.sumOf { it.totalTimeInForeground } }
            .sortedByDescending { it.second }
            .take(limit)
            .mapNotNull { (pkg, millis) ->
                val label = try {
                    val info = packageManager.getApplicationInfo(pkg, 0)
                    packageManager.getApplicationLabel(info).toString()
                } catch (error: Exception) {
                    null
                } ?: return@mapNotNull null
                UsedApp(pkg, label, millis)
            }
            .toList()
    }
}
