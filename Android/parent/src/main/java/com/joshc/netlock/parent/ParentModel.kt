package com.joshc.netlock.parent

import android.app.Application
import android.content.Context
import android.os.Build
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class AlertItem(val child: ChildRecord, val event: ChildEvent)

/** Holds the parent token, the children, and the alert list. */
class ParentModel(app: Application) : AndroidViewModel(app) {

    data class State(
        val token: String? = null,
        val parentName: String = "",
        val children: List<ChildRecord> = emptyList(),
        val viewed: Map<String, Set<String>> = emptyMap(),
        val isLoading: Boolean = false,
        val isSaving: Boolean = false,
        val error: String? = null,
        val message: String? = null
    ) {
        val alerts: List<AlertItem>
            get() = children
                .flatMap { child -> child.events.map { AlertItem(child, it) } }
                .sortedByDescending { it.event.at }

        fun hasUnseen(child: ChildRecord): Boolean {
            val seen = viewed[child.childId].orEmpty()
            return child.events.any { it.id !in seen }
        }

        val hasUnseenAlerts: Boolean
            get() = children.any { hasUnseen(it) }
    }

    private val prefs = app.getSharedPreferences("netlock_parent", Context.MODE_PRIVATE)
    private val pendingSettings = mutableMapOf<String, ChildSettings>()
    private val savingChildren = mutableSetOf<String>()
    private var claiming = false

    private val _state = MutableStateFlow(
        State(
            token = prefs.getString("token", null),
            parentName = prefs.getString("parentName", null)
                ?: Build.MODEL.ifBlank { "Parent phone" }
        )
    )
    val state: StateFlow<State> = _state

    init {
        if (_state.value.token != null) refresh()
    }

    private fun seenKey(childId: String) = "seen_$childId"
    private fun viewedKey(childId: String) = "viewed_$childId"

    private fun readIds(key: String): Set<String> =
        prefs.getStringSet(key, null)?.toSet() ?: emptySet()

    private fun writeIds(key: String, ids: Collection<String>) {
        // Keep only the newest 60 ids so the list never grows forever.
        val trimmed = ids.toList().takeLast(60).toSet()
        prefs.edit().putStringSet(key, trimmed).apply()
    }

    private fun loadViewed(children: List<ChildRecord>): Map<String, Set<String>> =
        children.associate { it.childId to readIds(viewedKey(it.childId)) }

    /** Pulls the child list. A failed refresh never shows an error while a list is shown. */
    fun refresh(silent: Boolean = false) {
        val token = _state.value.token ?: return
        if (_state.value.isLoading) return
        _state.update { it.copy(isLoading = true) }
        viewModelScope.launch {
            try {
                val list = ParentAPI.children(token)
                handleChildEvents(list)
                _state.update {
                    it.copy(
                        children = list,
                        viewed = loadViewed(list),
                        isLoading = false,
                        error = null
                    )
                }
            } catch (error: CancellationException) {
                _state.update { it.copy(isLoading = false) }
                throw error
            } catch (error: Exception) {
                val apiError = error as? ParentApiError
                if (apiError?.status == 401) {
                    disconnect()
                    _state.update { it.copy(isLoading = false, error = "The parent link expired. Add a child again to get a new link.") }
                } else {
                    val show = !silent && _state.value.children.isEmpty()
                    _state.update {
                        it.copy(
                            isLoading = false,
                            error = if (show) error.message ?: "Could not load children." else it.error
                        )
                    }
                }
            }
        }
    }

    private fun seedIfNeeded(child: ChildRecord) {
        val key = seenKey(child.childId)
        if (prefs.contains(key)) return
        val ids = child.events.map { it.id }
        writeIds(key, ids)
        writeIds(viewedKey(child.childId), ids)
    }

    /** Sends one local notification for each event this phone has not seen yet. */
    private fun handleChildEvents(list: List<ChildRecord>) {
        for (child in list) {
            val key = seenKey(child.childId)
            if (!prefs.contains(key)) {
                seedIfNeeded(child)
                continue
            }
            val seen = readIds(key)
            val fresh = child.events.filter { it.id !in seen }.sortedBy { it.at }
            if (fresh.isEmpty()) continue
            var updated = seen
            for (event in fresh) {
                ParentNotifier.post(
                    getApplication(),
                    "${child.name}: ${event.title()}",
                    event.detail
                )
                updated = updated + event.id
            }
            writeIds(key, updated)
        }
    }

    fun dismissMessage() {
        _state.update { it.copy(message = null, error = null) }
    }

    fun markViewed(childId: String) {
        val child = _state.value.children.firstOrNull { it.childId == childId } ?: return
        val ids = child.events.map { it.id }.toSet()
        writeIds(viewedKey(childId), ids)
        _state.update { it.copy(viewed = it.viewed + (childId to ids)) }
    }

    fun markAllViewed() {
        val children = _state.value.children
        for (child in children) {
            writeIds(viewedKey(child.childId), child.events.map { it.id })
        }
        _state.update { it.copy(viewed = loadViewed(children)) }
    }

    fun setParentName(name: String) {
        val clean = name.trim().ifEmpty { "Parent phone" }.take(60)
        prefs.edit().putString("parentName", clean).apply()
        _state.update { it.copy(parentName = clean) }
    }

    fun claimCode(rawCode: String) {
        val code = rawCode.uppercase().replace(Regex("[^A-Z0-9]"), "")
        if (code.length != 8) {
            _state.update { it.copy(error = "Enter the 8-character code shown on the child phone.") }
            return
        }
        val current = _state.value
        if (current.isSaving) return
        claiming = true
        _state.update { it.copy(isSaving = true, error = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.claimCode(code, current.parentName, current.token)
                prefs.edit().putString("token", result.token).apply()
                val merged = when {
                    result.children != null -> result.children
                    result.child != null -> (current.children + result.child).distinctBy { it.childId }
                    else -> current.children
                }
                merged.forEach(::seedIfNeeded)
                claiming = false
                _state.update {
                    it.copy(
                        token = result.token,
                        children = merged,
                        viewed = loadViewed(merged),
                        isSaving = savingChildren.isNotEmpty(),
                        message = "Child phone linked"
                    )
                }
                refresh(silent = true)
            } catch (error: CancellationException) {
                claiming = false
                _state.update { it.copy(isSaving = savingChildren.isNotEmpty()) }
                throw error
            } catch (error: Exception) {
                claiming = false
                _state.update {
                    it.copy(
                        isSaving = savingChildren.isNotEmpty(),
                        error = error.message ?: "Could not link the child phone."
                    )
                }
            }
        }
    }

    /**
     * Saves the full settings record. The local child updates right away, so
     * the screens never jump back while a request is in flight. Changes made
     * during a save are queued and sent in order.
     */
    fun saveSettings(childId: String, settings: ChildSettings) {
        val token = _state.value.token ?: return
        replace(childId) { it.copy(settings = settings) }
        pendingSettings[childId] = settings
        if (savingChildren.add(childId)) pumpSaves(token, childId)
        updateSaving()
    }

    private fun pumpSaves(token: String, childId: String) {
        viewModelScope.launch {
            try {
                while (true) {
                    val next = pendingSettings[childId] ?: break
                    val saved = try {
                        ParentAPI.updateSettings(token, childId, next)
                    } catch (error: CancellationException) {
                        throw error
                    } catch (error: Exception) {
                        if (pendingSettings[childId] == next) pendingSettings.remove(childId)
                        _state.update { it.copy(error = error.message ?: "Could not send the settings.") }
                        continue
                    }
                    if (pendingSettings[childId] == next) {
                        pendingSettings.remove(childId)
                        replace(childId) { it.copy(settings = saved) }
                    }
                }
            } finally {
                savingChildren.remove(childId)
                updateSaving()
            }
        }
    }

    private fun updateSaving() {
        _state.update { it.copy(isSaving = claiming || savingChildren.isNotEmpty()) }
    }

    fun rename(childId: String, name: String) {
        val token = _state.value.token ?: return
        val clean = name.trim().take(60)
        if (clean.isEmpty()) return
        viewModelScope.launch {
            try {
                val saved = ParentAPI.rename(token, childId, clean)
                replace(childId) { it.copy(name = saved) }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not rename the child phone.") }
            }
        }
    }

    fun unlink(childId: String) {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                ParentAPI.unlink(token, childId)
                _state.update { current ->
                    current.copy(
                        children = current.children.filterNot { it.childId == childId },
                        viewed = current.viewed - childId,
                        message = "Child phone removed"
                    )
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not remove the child phone.") }
            }
        }
    }

    fun disconnect() {
        prefs.edit().remove("token").apply()
        _state.update {
            State(
                parentName = it.parentName,
                message = "This parent phone is disconnected."
            )
        }
    }

    private fun replace(childId: String, change: (ChildRecord) -> ChildRecord) {
        _state.update { current ->
            current.copy(
                children = current.children.map { if (it.childId == childId) change(it) else it }
            )
        }
    }
}
