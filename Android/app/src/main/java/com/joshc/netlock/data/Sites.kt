package com.joshc.netlock.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Sites the parent adds on top of the bundled list. Stored as newline-joined
 * text so the order stays stable, and capped at 50 like the iOS app.
 */
object Sites {
    private const val KEY = "blockedSites"
    const val MAX = 50

    private lateinit var settings: android.content.SharedPreferences
    private val _flow = MutableStateFlow<List<String>>(emptyList())
    val flow: StateFlow<List<String>> = _flow

    fun init(context: Context) {
        settings = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        _flow.value = read()
    }

    fun current(): List<String> = _flow.value

    fun add(raw: String): Boolean {
        val domain = normalize(raw) ?: return false
        if (_flow.value.size >= MAX || _flow.value.contains(domain)) return false
        save(_flow.value + domain)
        return true
    }

    fun remove(domain: String) {
        save(_flow.value.filterNot { it == domain })
    }

    /** Replaces the whole list, as sent by the parent phone. */
    fun replace(raw: List<String>) {
        val out = ArrayList<String>()
        for (item in raw) {
            val domain = normalize(item) ?: continue
            if (out.contains(domain)) continue
            out.add(domain)
            if (out.size >= MAX) break
        }
        save(out)
    }

    private fun save(list: List<String>) {
        settings.edit().putString(KEY, list.joinToString("\n")).apply()
        _flow.value = list
    }

    private fun read(): List<String> {
        val text = settings.getString(KEY, "") ?: ""
        return text.lineSequence()
            .map { it.trim().lowercase() }
            .filter { it.contains(".") && !it.contains(" ") }
            .take(MAX)
            .toList()
    }

    private fun normalize(raw: String): String? {
        var name = raw.trim().lowercase()
            .removePrefix("https://")
            .removePrefix("http://")
        name = name.substringBefore('/')
        name = name.removeSuffix(".")
        if (!name.contains(".") || name.contains(" ")) return null
        return name
    }
}
