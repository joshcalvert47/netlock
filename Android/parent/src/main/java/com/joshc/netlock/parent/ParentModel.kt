package com.joshc.netlock.parent

import android.app.Application
import android.content.Context
import android.os.Build
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Holds the parent token, the children and the open child screen. */
class ParentModel(app: Application) : AndroidViewModel(app) {

    data class State(
        val token: String? = null,
        val parentName: String = "",
        val children: List<ChildRecord> = emptyList(),
        val isLoading: Boolean = false,
        val isSaving: Boolean = false,
        val error: String? = null,
        val message: String? = null,
        val openChildId: String? = null,
        val showAddChild: Boolean = false,
        val showSettings: Boolean = false
    )

    private val prefs = app.getSharedPreferences("netlock_parent", Context.MODE_PRIVATE)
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

    fun refresh() {
        val token = _state.value.token ?: return
        if (_state.value.isLoading) return
        _state.update { it.copy(isLoading = true, error = null) }
        viewModelScope.launch {
            try {
                val list = ParentAPI.children(token)
                _state.update { it.copy(children = list, isLoading = false) }
            } catch (error: Exception) {
                _state.update { it.copy(isLoading = false, error = error.message ?: "Could not load children.") }
            }
        }
    }

    fun dismissMessage() {
        _state.update { it.copy(message = null, error = null) }
    }

    fun openChild(childId: String?) {
        _state.update { it.copy(openChildId = childId) }
    }

    fun showAddChild(show: Boolean) {
        _state.update { it.copy(showAddChild = show, error = null) }
    }

    fun showSettings(show: Boolean) {
        _state.update { it.copy(showSettings = show) }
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
        _state.update { it.copy(isSaving = true, error = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.claimCode(code, current.parentName, current.token)
                prefs.edit().putString("token", result.token).apply()
                _state.update {
                    it.copy(
                        token = result.token,
                        isSaving = false,
                        showAddChild = false,
                        message = "Child phone linked"
                    )
                }
                refresh()
            } catch (error: Exception) {
                _state.update { it.copy(isSaving = false, error = error.message ?: "Could not link the child phone.") }
            }
        }
    }

    fun saveSettings(childId: String, settings: ChildSettings) {
        val token = _state.value.token ?: return
        if (_state.value.isSaving) return
        _state.update { it.copy(isSaving = true, error = null) }
        viewModelScope.launch {
            try {
                ParentAPI.updateSettings(token, childId, settings)
                _state.update { it.copy(isSaving = false, message = "Settings sent to the child phone") }
                refresh()
            } catch (error: Exception) {
                _state.update {
                    it.copy(isSaving = false, error = error.message ?: "Could not send the settings.")
                }
            }
        }
    }

    fun rename(childId: String, name: String) {
        val token = _state.value.token ?: return
        val clean = name.trim().take(60)
        if (clean.isEmpty()) return
        viewModelScope.launch {
            try {
                ParentAPI.rename(token, childId, clean)
                refresh()
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not rename the child phone.") }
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

    fun unlink(childId: String) {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                ParentAPI.unlink(token, childId)
                _state.update { it.copy(openChildId = null, message = "Child phone removed") }
                refresh()
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not remove the child phone.") }
            }
        }
    }
}
