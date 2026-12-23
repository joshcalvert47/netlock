package com.joshc.netlock.parent

import android.content.Context
import org.json.JSONObject

/** Alert kinds this parent phone wants to receive. Missing kinds stay on. */
data class ParentAlertFilters(
    val request: Boolean = true,
    val setting: Boolean = true,
    val pin: Boolean = true,
    val tamper: Boolean = true,
    val unlink: Boolean = true,
    val parent: Boolean = true
) {
    fun allows(kind: String?): Boolean = when (kind) {
        "request" -> request
        "setting" -> setting
        "pin" -> pin
        "tamper" -> tamper
        "unlink" -> unlink
        "parent" -> parent
        else -> true
    }

    fun toJson(): JSONObject = JSONObject()
        .put("request", request)
        .put("setting", setting)
        .put("pin", pin)
        .put("tamper", tamper)
        .put("unlink", unlink)
        .put("parent", parent)

    companion object {
        fun fromJson(json: JSONObject?): ParentAlertFilters {
            if (json == null) return ParentAlertFilters()
            return ParentAlertFilters(
                request = json.optBoolean("request", true),
                setting = json.optBoolean("setting", true),
                pin = json.optBoolean("pin", true),
                tamper = json.optBoolean("tamper", true),
                unlink = json.optBoolean("unlink", true),
                parent = json.optBoolean("parent", true)
            )
        }
    }
}

/** Stores the filter choice locally so push and local alerts can check it. */
object ParentAlertFiltersStore {
    private const val PREFS = "netlock_parent"
    private const val KEY = "alertFilters"

    fun load(context: Context): ParentAlertFilters {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
        if (raw.isNullOrBlank()) return ParentAlertFilters()
        return try {
            ParentAlertFilters.fromJson(JSONObject(raw))
        } catch (_: Exception) {
            ParentAlertFilters()
        }
    }

    fun save(context: Context, filters: ParentAlertFilters) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, filters.toJson().toString())
            .apply()
    }

    fun allows(context: Context, kind: String?): Boolean = load(context).allows(kind)
}
