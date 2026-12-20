package com.joshc.netlock.parent

import android.app.Application
import android.content.Context
import android.os.Build
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.google.firebase.messaging.FirebaseMessaging
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

data class AlertItem(val child: ChildRecord, val event: ChildEvent)

/** Turns an open site request into an alert row event. */
private fun requestEvent(request: SiteRequest): ChildEvent {
    val suffix = request.note.takeIf { it.isNotBlank() }?.let { " — $it" } ?: ""
    return ChildEvent(id = request.id, kind = "request", detail = request.domain + suffix, at = request.at)
}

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
        val message: String? = null,
        val inviteCode: String? = null,
        val inviteExpiresAt: Long = 0L,
        val pendingChildId: String? = null,
        val pendingRequestId: String? = null,
        val pushOn: Boolean = false
    ) {
        val alerts: List<AlertItem>
            get() = children
                .flatMap { child ->
                    child.events.map { AlertItem(child, it) } +
                        child.requests.filter { it.isOpen }.map { AlertItem(child, requestEvent(it)) }
                }
                .sortedByDescending { it.event.at }

        fun hasUnseen(child: ChildRecord): Boolean {
            val seen = viewed[child.childId].orEmpty()
            return child.events.any { it.id !in seen } ||
                child.requests.any { it.isOpen && it.id !in seen }
        }

        val hasUnseenAlerts: Boolean
            get() = children.any { hasUnseen(it) }

        val openRequests: Int
            get() = children.sumOf { child -> child.requests.count { it.isOpen } }
    }

    private val prefs = app.getSharedPreferences("netlock_parent", Context.MODE_PRIVATE)
    private val pendingSettings = mutableMapOf<String, ChildSettings>()
    private val savingChildren = mutableSetOf<String>()
    private var claiming = false

    private val _state = MutableStateFlow(
        State(
            token = prefs.getString("token", null),
            parentName = prefs.getString("parentName", null)
                ?: Build.MODEL.ifBlank { "Parent phone" },
            pushOn = prefs.getBoolean("pushRegistered", false)
        )
    )
    val state: StateFlow<State> = _state

    init {
        ParentAPI.configure(app.getString(R.string.family_server_url))
        if (_state.value.token != null) {
            refresh()
            registerPush()
        }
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
                val page = ParentAPI.children(token)
                handleChildEvents(page.children)
                _state.update {
                    it.copy(
                        children = page.children,
                        viewed = loadViewed(page.children),
                        isLoading = false,
                        error = null
                    )
                }
                if (page.renewSoon) renewToken(token)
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

    /** Replaces a token that is close to expiry, and re-registers push with it. */
    private suspend fun renewToken(oldToken: String) {
        try {
            val renewed = ParentAPI.refreshToken(oldToken)
            if (renewed.token.isBlank()) return
            prefs.edit().putString("token", renewed.token).apply()
            _state.update { it.copy(token = renewed.token) }
            // The push device is keyed by the token, so register it again.
            prefs.edit().putBoolean("pushRegistered", false).apply()
            registerPush()
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            // Try again on the next refresh while the old token is still valid.
        }
    }

    // MARK: - Push

    /** Asks Firebase for the device token, then registers it with the family server. */
    fun registerPush() {
        val token = _state.value.token ?: return
        viewModelScope.launch { registerPushNow(token) }
    }

    private suspend fun registerPushNow(token: String) {
        val pushToken = currentFcmToken()
        if (pushToken.isNullOrBlank()) {
            _state.update { it.copy(pushOn = false) }
            return
        }
        val alreadySent = prefs.getString("registeredPush", null) == pushToken && prefs.getBoolean("pushRegistered", false)
        if (alreadySent) {
            _state.update { it.copy(pushOn = true) }
            return
        }
        try {
            ParentAPI.registerPush(token, pushToken)
            prefs.edit().putString("registeredPush", pushToken).putBoolean("pushRegistered", true).apply()
            _state.update { it.copy(pushOn = true) }
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            _state.update { it.copy(pushOn = false) }
        }
    }

    private suspend fun currentFcmToken(): String? = suspendCancellableCoroutine { cont ->
        try {
            // Fails when google-services.json is missing: push is then skipped.
            FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                val value = if (task.isSuccessful) task.result else null
                cont.resume(value?.takeIf { it.isNotBlank() })
            }
        } catch (_: Exception) {
            cont.resume(null)
        }
    }

    /** Called when the parent taps a push notification. */
    fun onNotificationTap(childId: String?, eventId: String?, kind: String? = null) {
        _state.update {
            it.copy(
                pendingChildId = childId?.takeIf { value -> value.isNotBlank() } ?: it.pendingChildId,
                // The app checks the loaded data: an open site request opens
                // the allow or deny screen, anything else opens the child page.
                pendingRequestId = eventId?.takeIf { value -> value.isNotBlank() } ?: it.pendingRequestId
            )
        }
        refresh(silent = true)
    }

    /** Opens the allow or deny screen for one site request. */
    fun reviewRequest(childId: String, requestId: String) {
        _state.update { it.copy(pendingChildId = childId, pendingRequestId = requestId) }
    }

    fun clearPendingChild() {
        _state.update { it.copy(pendingChildId = null) }
    }

    fun clearPendingRequest() {
        _state.update { it.copy(pendingRequestId = null) }
    }

    private fun seedIfNeeded(child: ChildRecord) {
        val key = seenKey(child.childId)
        if (prefs.contains(key)) return
        val ids = child.events.map { it.id } + child.requests.filter { it.isOpen }.map { it.id }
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
            // Site requests are stored apart from events on the server, so add
            // them here to raise a local notification when one arrives.
            val all = child.events + child.requests.filter { it.isOpen }.map(::requestEvent)
            val fresh = all.filter { it.id !in seen }.sortedBy { it.at }
            if (fresh.isEmpty()) continue
            var updated = seen
            for (event in fresh) {
                ParentNotifier.post(
                    getApplication(),
                    "${child.name}: ${event.title()}",
                    event.detail,
                    childId = child.childId,
                    eventId = event.id,
                    kind = event.kind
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
        val ids = (child.events.map { it.id } + child.requests.filter { it.isOpen }.map { it.id }).toSet()
        writeIds(viewedKey(childId), ids)
        _state.update { it.copy(viewed = it.viewed + (childId to ids)) }
    }

    fun markAllViewed() {
        val children = _state.value.children
        for (child in children) {
            writeIds(viewedKey(child.childId), child.events.map { it.id } + child.requests.filter { it.isOpen }.map { it.id })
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
                val merged = ((result.children ?: current.children) + listOfNotNull(result.child)).distinctBy { it.childId }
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
                registerPushNow(result.token)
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

    /** Joins another parent phone's family with an invite code. */
    fun joinFamily(rawCode: String) {
        val code = rawCode.uppercase().replace(Regex("[^A-Z0-9]"), "")
        if (code.length != 8) {
            _state.update { it.copy(error = "Enter the 8-character invite code.") }
            return
        }
        val current = _state.value
        if (current.isSaving) return
        claiming = true
        _state.update { it.copy(isSaving = true, error = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.joinFamily(code, current.parentName)
                if (result.token.isBlank()) {
                    claiming = false
                    _state.update { it.copy(isSaving = savingChildren.isNotEmpty(), error = "Could not join the family.") }
                    return@launch
                }
                prefs.edit().putString("token", result.token).apply()
                val list = result.children.orEmpty()
                list.forEach(::seedIfNeeded)
                claiming = false
                _state.update {
                    it.copy(
                        token = result.token,
                        children = list,
                        viewed = loadViewed(list),
                        isSaving = savingChildren.isNotEmpty(),
                        message = "Joined the family"
                    )
                }
                registerPushNow(result.token)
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
                        error = error.message ?: "Could not join the family."
                    )
                }
            }
        }
    }

    /**
     * Saves the full settings record. The local child updates right away, so
     * the screens never jump back while a request is in flight. Changes made
     * during a save are queued and sent in order. A 409 means another parent
     * phone changed the settings first: the newest settings are loaded instead.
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
                        val apiError = error as? ParentApiError
                        if (apiError?.status == 409) {
                            pendingSettings.remove(childId)
                            val serverSettings = apiError.body
                                ?.optJSONObject("settings")
                                ?.let { ChildSettings.fromJson(it) }
                            if (serverSettings != null) {
                                replace(childId) { it.copy(settings = serverSettings) }
                            }
                            _state.update {
                                it.copy(error = "These settings changed on another parent phone. The latest settings are now shown.")
                            }
                            refresh(silent = true)
                            break
                        }
                        if (apiError?.status == 401) {
                            disconnect()
                            break
                        }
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

    /** Allows or denies a site request from the child phone. */
    fun answerRequest(childId: String, requestId: String, allow: Boolean, minutes: Long?) {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                val result = ParentAPI.answerRequest(token, childId, requestId, allow, minutes)
                replace(childId) { child ->
                    val requests = child.requests.map { item ->
                        if (item.id == requestId) result.request ?: item else item
                    }
                    child.copy(
                        requests = requests,
                        settings = result.settings ?: child.settings
                    )
                }
                refresh(silent = true)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not answer the request.") }
                refresh(silent = true)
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

    /** Creates a code another parent phone can use to join this family. */
    fun createInvite() {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                val invite = ParentAPI.invite(token)
                if (invite.code.isBlank()) return@launch
                _state.update {
                    it.copy(
                        inviteCode = invite.code,
                        inviteExpiresAt = System.currentTimeMillis() + invite.expiresIn * 1000L
                    )
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not make an invite code.") }
            }
        }
    }

    fun clearInvite() {
        _state.update { it.copy(inviteCode = null, inviteExpiresAt = 0L) }
    }

    /** Deletes the family and everything stored for it. */
    fun deleteFamily() {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                ParentAPI.deleteFamily(token)
                clearLocal("Family data deleted")
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not delete the family data.") }
            }
        }
    }

    fun disconnect() {
        val token = _state.value.token
        prefs.edit().remove("token").apply()
        if (token != null) {
            viewModelScope.launch {
                try {
                    ParentAPI.removePush(token)
                    ParentAPI.revoke(token)
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    // The token is already forgotten here; the server copy expires on its own.
                }
            }
        }
        prefs.edit()
            .remove("token")
            .putBoolean("pushRegistered", false)
            .putString("registeredPush", null)
            .apply()
        _state.update {
            State(
                parentName = it.parentName,
                message = "This parent phone is disconnected.",
                pendingChildId = null
            )
        }
    }

    private fun clearLocal(message: String) {
        prefs.edit()
            .remove("token")
            .putBoolean("pushRegistered", false)
            .putString("registeredPush", null)
            .apply()
        _state.update {
            State(
                parentName = it.parentName,
                message = message,
                pendingChildId = null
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
