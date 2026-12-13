package com.joshc.netlock.data

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONArray
import org.json.JSONObject

/**
 * The Android version of the iOS tamper log: what happened, newest first, kept
 * on this phone only. Nothing is sent anywhere.
 */
object EventLog {
    data class Event(val at: Long, val kind: String, val detail: String)

    private const val KEY = "events"
    private const val LIMIT = 50

    private lateinit var prefs: SharedPreferences
    private val _flow = MutableStateFlow<List<Event>>(emptyList())
    val flow: StateFlow<List<Event>> = _flow

    fun init(context: Context) {
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        _flow.value = read()
    }

    fun log(kind: String, detail: String) {
        val list = (listOf(Event(System.currentTimeMillis(), kind, detail)) + _flow.value).take(LIMIT)
        save(list)
        _flow.value = list
    }

    fun clear() {
        save(emptyList())
        _flow.value = emptyList()
    }

    private fun read(): List<Event> {
        val text = prefs.getString(KEY, "[]") ?: "[]"
        return try {
            val array = JSONArray(text)
            buildList {
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    add(
                        Event(
                            at = item.optLong("at"),
                            kind = item.optString("kind"),
                            detail = item.optString("detail")
                        )
                    )
                }
            }
        } catch (error: Exception) {
            emptyList()
        }
    }

    private fun save(list: List<Event>) {
        val array = JSONArray()
        for (event in list) {
            array.put(
                JSONObject()
                    .put("at", event.at)
                    .put("kind", event.kind)
                    .put("detail", event.detail)
            )
        }
        prefs.edit().putString(KEY, array.toString()).apply()
    }
}
