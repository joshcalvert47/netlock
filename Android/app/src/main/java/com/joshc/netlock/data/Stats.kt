package com.joshc.netlock.data

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * Lookups the filter answered, grouped by day, plus which sites were blocked
 * today, for the weekly report and the home screen widget. Kept in small JSON
 * blobs on this phone only. Counts are batched in memory and written every 20
 * lookups so a busy network does not write preferences on every packet.
 */
object Stats {
    data class Day(
        val day: String,
        val label: String,
        val queries: Long,
        val blocked: Long,
        val focusMinutes: Int = 0,
        val focusSessions: Int = 0,
        val limitMinutes: Int = 0,
        val screenMinutes: Int = 0,
        val usageMeasured: Boolean = false
    ) {
        /** A day meets the goal when a daily limit is set and screen time stayed under it. */
        val goalMet: Boolean
            get() = limitMinutes > 0 && usageMeasured && screenMinutes <= limitMinutes
    }
    data class HostCount(val host: String, val count: Long)
    data class Comparison(val thisWeek: Long, val lastWeek: Long)

    private const val KEY = "dailyStats"
    private const val KEY_HOSTS = "blockedHostStats"
    private const val BATCH = 20
    private const val KEEP_DAYS = 15
    private const val MAX_HOSTS = 100

    private lateinit var prefs: SharedPreferences
    private var context: Context? = null

    private val _flow = MutableStateFlow<List<Day>>(emptyList())
    val flow: StateFlow<List<Day>> = _flow

    private var pendingQueries = 0L
    private var pendingBlocked = 0L
    private val pendingHosts = HashMap<String, Long>()
    private var dayKey = ""

    private val dayFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US)

    fun init(context: Context) {
        this.context = context.applicationContext
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        dayKey = dayFormat.format(Date())
        _flow.value = recent()
    }

    /** One DNS lookup was answered. */
    @Synchronized
    fun record(blocked: Boolean, host: String? = null) = recordLocked(blocked, host, true)

    /** A clean lookup whose answer hid a blocked name; only one count was missing. */
    @Synchronized
    fun recordCnameBlock(host: String? = null) = recordLocked(true, host, false)

    private fun recordLocked(blocked: Boolean, host: String?, query: Boolean) {
        if (!::prefs.isInitialized) return
        val today = dayFormat.format(Date())
        if (today != dayKey) {
            flushLocked()
            dayKey = today
        }
        if (query) pendingQueries += 1
        if (blocked) {
            pendingBlocked += 1
            val name = host?.trim()?.lowercase()?.removePrefix("www.")
            if (!name.isNullOrEmpty()) {
                pendingHosts[name] = (pendingHosts[name] ?: 0L) + 1
            }
        }
        if (pendingQueries >= BATCH || pendingBlocked >= BATCH) flushLocked()
    }

    /** Writes any batched counts now, for example when the filter stops. */
    @Synchronized
    fun flush() {
        if (::prefs.isInitialized) flushLocked()
    }

    private fun flushLocked() {
        if (pendingQueries == 0L && pendingBlocked == 0L && pendingHosts.isEmpty()) return
        val all = readAll()
        val entry = all.optJSONObject(dayKey) ?: JSONObject()
        entry.put("q", entry.optLong("q") + pendingQueries)
        entry.put("b", entry.optLong("b") + pendingBlocked)
        all.put(dayKey, entry)

        // Keep fifteen days: the report shows seven and compares with the
        // seven before that.
        val cutoff = dayFormat.format(Date(System.currentTimeMillis() - KEEP_DAYS * 86_400_000L))
        val keys = all.keys().asSequence().toList()
        for (key in keys) {
            if (key < cutoff) all.remove(key)
        }
        prefs.edit().putString(KEY, all.toString()).apply()
        if (pendingHosts.isNotEmpty()) writeHosts(pendingHosts)
        pendingQueries = 0
        pendingBlocked = 0
        pendingHosts.clear()
        _flow.value = recent()
        context?.let { com.joshc.netlock.widget.NetlockWidget.update(it) }
    }

    /** Adds one finished focus session to today's record. */
    @Synchronized
    fun recordFocus(minutes: Int) {
        if (!::prefs.isInitialized || minutes <= 0) return
        val all = readAll()
        val today = dayFormat.format(Date())
        val entry = all.optJSONObject(today) ?: JSONObject()
        entry.put("f", entry.optInt("f") + minutes)
        entry.put("fs", entry.optInt("fs") + 1)
        all.put(today, entry)
        prefs.edit().putString(KEY, all.toString()).apply()
        _flow.value = recent()
    }

    /** Stores today's whole-device screen time and daily limit for the week goal. */
    @Synchronized
    fun recordDailyGoal(screenMinutes: Int, limitMinutes: Int, measured: Boolean) {
        if (!::prefs.isInitialized) return
        val all = readAll()
        val today = dayFormat.format(Date())
        val entry = all.optJSONObject(today) ?: JSONObject()
        val limit = limitMinutes.coerceAtLeast(0)
        val screen = screenMinutes.coerceAtLeast(0)
        val changed = (entry.optInt("lim") != limit && (limit > 0 || entry.has("lim"))) ||
            (measured && (entry.optInt("su") != screen || !entry.optBoolean("u", false) || entry.optInt("lim") != limit))
        if (!changed) return
        entry.put("lim", limit)
        if (measured) {
            entry.put("su", screen)
            entry.put("u", true)
        }
        all.put(today, entry)
        prefs.edit().putString(KEY, all.toString()).apply()
        _flow.value = recent()
    }

    /** Days in a row that met the goal, ending today or yesterday. */
    fun goalStreak(): Int {
        val days = recent(14)
        var index = days.lastIndex
        // Today is still in progress, so a not-yet-met today does not break the streak.
        if (index >= 0 && !days[index].goalMet) index -= 1
        var streak = 0
        while (index >= 0 && days[index].goalMet) {
            streak += 1
            index -= 1
        }
        return streak
    }

    /** The last `days` days, oldest first, with zero days filled in. */
    fun recent(days: Int = 7): List<Day> {
        val all = if (::prefs.isInitialized) readAll() else JSONObject()
        val calendar = Calendar.getInstance()
        val labelFormat = SimpleDateFormat("EEE", Locale.getDefault())
        val result = mutableListOf<Day>()
        for (offset in days - 1 downTo 0) {
            val copy = calendar.clone() as Calendar
            copy.add(Calendar.DAY_OF_YEAR, -offset)
            val key = dayFormat.format(copy.time)
            val entry = all.optJSONObject(key)
            result.add(
                Day(
                    day = key,
                    label = labelFormat.format(copy.time),
                    queries = entry?.optLong("q") ?: 0L,
                    blocked = entry?.optLong("b") ?: 0L,
                    focusMinutes = entry?.optInt("f") ?: 0,
                    focusSessions = entry?.optInt("fs") ?: 0,
                    limitMinutes = entry?.optInt("lim") ?: 0,
                    screenMinutes = entry?.optInt("su") ?: 0,
                    usageMeasured = entry?.optBoolean("u", false) ?: false
                )
            )
        }
        return result
    }

    /** Blocked lookups this week and the week before, for the comparison line. */
    fun comparison(): Comparison {
        val days = recent(14)
        val thisWeek = days.takeLast(7).sumOf { it.blocked }
        val lastWeek = days.take(7).sumOf { it.blocked }
        return Comparison(thisWeek, lastWeek)
    }

    /** The sites blocked most often today, with the count for each. */
    @Synchronized
    fun topHosts(limit: Int = 5): List<HostCount> {
        if (!::prefs.isInitialized) return emptyList()
        val counts = readHosts()
        for ((host, count) in pendingHosts) {
            counts[host] = (counts[host] ?: 0L) + count
        }
        return counts.entries
            .sortedByDescending { it.value }
            .take(limit)
            .map { HostCount(it.key, it.value) }
    }

    private fun writeHosts(added: Map<String, Long>) {
        val today = dayFormat.format(Date())
        val stored = readHostsRaw()
        val counts = if (stored.optString("day") == today) {
            stored.optJSONObject("counts") ?: JSONObject()
        } else {
            JSONObject()
        }
        for ((host, count) in added) {
            counts.put(host, counts.optLong(host) + count)
        }
        // Keep the list bounded: drop the least-used sites if it grows too big.
        if (counts.length() > MAX_HOSTS) {
            val sorted = counts.keys().asSequence()
                .sortedByDescending { counts.optLong(it) }
                .toList()
            val trimmed = JSONObject()
            for (host in sorted.take(MAX_HOSTS)) trimmed.put(host, counts.optLong(host))
            prefs.edit()
                .putString(KEY_HOSTS, JSONObject().put("day", today).put("counts", trimmed).toString())
                .apply()
        } else {
            prefs.edit()
                .putString(KEY_HOSTS, JSONObject().put("day", today).put("counts", counts).toString())
                .apply()
        }
    }

    private fun readHostsRaw(): JSONObject = try {
        JSONObject(prefs.getString(KEY_HOSTS, "{}") ?: "{}")
    } catch (error: Exception) {
        JSONObject()
    }

    private fun readHosts(): HashMap<String, Long> {
        val result = HashMap<String, Long>()
        val stored = readHostsRaw()
        if (stored.optString("day") != dayFormat.format(Date())) return result
        val counts = stored.optJSONObject("counts") ?: return result
        for (host in counts.keys()) {
            val count = counts.optLong(host)
            if (count > 0) result[host] = count
        }
        return result
    }

    private fun readAll(): JSONObject = try {
        JSONObject(prefs.getString(KEY, "{}") ?: "{}")
    } catch (error: Exception) {
        JSONObject()
    }
}
