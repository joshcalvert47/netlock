package com.joshc.netlock.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONArray
import org.json.JSONObject

/**
 * Sites a parent allowed, with an optional end time in milliseconds since
 * 1970. An allowed name wins over the blocklist and the keywords. Entries whose
 * time has passed are ignored. Stored as JSON in the app's preferences.
 */
object Allowlist {
    private const val KEY = "familyAllowedSites"
    const val MAX = 50

    data class Entry(val domain: String, val until: Long? = null)

    private lateinit var prefs: android.content.SharedPreferences
    private val _flow = MutableStateFlow<List<Entry>>(emptyList())
    val flow: StateFlow<List<Entry>> = _flow

    fun init(context: Context) {
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        _flow.value = read()
    }

    /** All entries, including expired ones, for the parent record. */
    fun entries(): List<Entry> = _flow.value

    /** Names that are allowed right now. */
    fun active(now: Long = System.currentTimeMillis()): List<String> =
        _flow.value
            .filter { it.until == null || it.until > now }
            .map { it.domain }

    /** Replaces the whole list, as sent by the parent phone. */
    fun replace(raw: List<Entry>) {
        val out = ArrayList<Entry>()
        for (entry in raw) {
            val domain = normalise(entry.domain) ?: continue
            if (out.any { it.domain == domain }) continue
            out.add(Entry(domain, entry.until?.takeIf { it > 0 }))
            if (out.size >= MAX) break
        }
        val array = JSONArray()
        for (entry in out) {
            val obj = JSONObject()
            obj.put("domain", entry.domain)
            if (entry.until != null) obj.put("until", entry.until) else obj.put("until", JSONObject.NULL)
            array.put(obj)
        }
        if (::prefs.isInitialized) {
            prefs.edit().putString(KEY, array.toString()).apply()
        }
        _flow.value = out
    }

    private fun read(): List<Entry> {
        if (!::prefs.isInitialized) return emptyList()
        val raw = prefs.getString(KEY, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            buildList {
                for (index in 0 until array.length()) {
                    val obj = array.optJSONObject(index) ?: continue
                    val domain = normalise(obj.optString("domain")) ?: continue
                    val until = if (obj.isNull("until")) null else obj.optLong("until").takeIf { it > 0 }
                    if (none { it.domain == domain }) add(Entry(domain, until))
                    if (size >= MAX) break
                }
            }
        } catch (error: Exception) {
            emptyList()
        }
    }

    private fun normalise(raw: String): String? {
        var name = raw.trim().lowercase()
            .removePrefix("https://")
            .removePrefix("http://")
        name = name.substringBefore('/')
        name = name.removeSuffix(".")
        if (!name.contains(".") || name.contains(" ")) return null
        if (name.length > 253) return null
        return name
    }
}
