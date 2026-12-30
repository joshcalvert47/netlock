package com.joshc.netlock.parent

import com.joshc.netlock.R
import android.app.Application
import android.content.Context
import android.os.Build
import android.provider.Settings
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.google.firebase.messaging.FirebaseMessaging
import com.joshc.netlock.data.SecretStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.Locale
import kotlin.coroutines.resume

data class AlertItem(val child: ChildRecord, val event: ChildEvent)

/** Where the email account flow is: no code yet, waiting for a verify code, or resetting a password. */
enum class AuthStep { IDLE, VERIFY, RESET }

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
        val accountEmail: String? = null,
        val isOwner: Boolean = false,
        val invites: List<ParentInvite> = emptyList(),
        val inviteBusy: Boolean = false,
        val inviteError: String? = null,
        val inviteMessage: String? = null,
        val authBusy: Boolean = false,
        val authStep: AuthStep = AuthStep.IDLE,
        val authEmail: String = "",
        val authError: String? = null,
        val authNotice: String? = null,
        val pendingChildId: String? = null,
        val pendingRequestId: String? = null,
        /// True once a refresh has finished after a notification tap, so the
        /// screen is chosen from fresh data and not from the cached list.
        val pendingRefreshed: Boolean = false,
        val pushOn: Boolean = false,
        val isOffline: Boolean = false,
        val extraChildren: Int = 0,
        val maxChildren: Int = 2,
        val childCount: Int = 0,
        val ownerToken: String? = null,
        val ownerExpiresAt: Long = 0L,
        val ownerCodes: List<OwnerCode> = emptyList(),
        val ownerTotals: OwnerTotals = OwnerTotals(),
        val ownerBusy: Boolean = false,
        val ownerError: String? = null,
        val ownerMessage: String? = null,
        val lastCreatedOwnerCode: String? = null,
        val alertFilters: ParentAlertFilters = ParentAlertFilters()
    ) {
        /** True when a parent email account is signed in. Parent mode needs one. */
        val isSignedIn: Boolean
            get() = token != null && !accountEmail.isNullOrBlank()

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
    private val appContext: Context = app.applicationContext
    private val pendingSettings = mutableMapOf<String, ChildSettings>()
    private val savingChildren = mutableSetOf<String>()
    private var claiming = false
    private var redeeming = false

    private val storedToken: String? = SecretStore.get(appContext, "netlock_parent", "token")
    private val cachedChildren: List<ChildRecord> = ParentAPI.parseCachedChildren(prefs.getString("cachedChildren", null))
    private val storedOwnerExpiry = prefs.getLong("ownerExpiresAt", 0L)
    private val storedOwnerToken: String? = SecretStore.get(appContext, "netlock_parent", "ownerToken")
        ?.takeIf { storedOwnerExpiry > System.currentTimeMillis() }
        ?: run {
            SecretStore.remove(appContext, "netlock_parent", "ownerToken")
            prefs.edit().remove("ownerExpiresAt").apply()
            null
        }

    /** The name of this phone, like "Sacha's phone". Falls back to the model. */
    private val defaultParentName: String
        get() {
            val system = try {
                Settings.Global.getString(appContext.contentResolver, Settings.Global.DEVICE_NAME)
            } catch (error: Exception) {
                null
            }
            return system?.takeIf { it.isNotBlank() } ?: Build.MODEL.ifBlank { "Parent phone" }
        }

    private val _state = MutableStateFlow(
        State(
            token = storedToken,
            parentName = prefs.getString("parentName", null)
                ?: defaultParentName,
            children = cachedChildren,
            viewed = loadViewed(cachedChildren),
            pushOn = prefs.getBoolean("pushRegistered", false),
            isOffline = cachedChildren.isNotEmpty(),
            ownerToken = storedOwnerToken,
            ownerExpiresAt = if (storedOwnerToken != null) storedOwnerExpiry else 0L,
            accountEmail = if (storedToken != null) prefs.getString("accountEmail", null) else null,
            alertFilters = ParentAlertFiltersStore.load(appContext)
        )
    )
    val state: StateFlow<State> = _state

    init {
        ParentAPI.configure(app.getString(R.string.family_server_url))
        if (_state.value.token != null) {
            refresh()
            registerPush()
        }
        if (_state.value.ownerToken != null) refreshOwnerCodes()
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
                ParentAlertFiltersStore.save(appContext, page.alertFilters)
                handleChildEvents(page.children, page.alertFilters)
                prefs.edit()
                    .putString("cachedChildren", ParentAPI.encodeChildren(page.children))
                    .putString("accountEmail", page.accountEmail)
                    .apply()
                _state.update {
                    it.copy(
                        children = page.children,
                        viewed = loadViewed(page.children),
                        extraChildren = page.extraChildren,
                        maxChildren = page.maxChildren,
                        childCount = page.childCount,
                        alertFilters = page.alertFilters,
                        accountEmail = page.accountEmail,
                        isOwner = page.isOwner,
                        isLoading = false,
                        error = null,
                        isOffline = false
                    )
                }
                refreshInvites()
                if (page.renewSoon) renewToken(token)
            } catch (error: CancellationException) {
                _state.update { it.copy(isLoading = false) }
                throw error
            } catch (error: Exception) {
                val apiError = error as? ParentApiError
                if (apiError?.status == 401) {
                    disconnect()
                    _state.update { it.copy(isLoading = false, error = "You were signed out. Sign in again with your email and password.") }
                } else {
                    val show = !silent && _state.value.children.isEmpty()
                    _state.update {
                        it.copy(
                            isLoading = false,
                            isOffline = apiError?.status != 401,
                            error = if (show) error.message ?: "Could not load children." else it.error
                        )
                    }
                }
            }
            // A pending notification tap can be resolved now, even offline with
            // the cached list as the best known state.
            _state.update { it.copy(pendingRefreshed = true) }
        }
    }

    /** Replaces a token that is close to expiry, and re-registers push with it. */
    private suspend fun renewToken(oldToken: String) {
        try {
            val renewed = ParentAPI.refreshToken(oldToken)
            if (renewed.token.isBlank()) return
            SecretStore.put(appContext, "netlock_parent", "token", renewed.token)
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

    /** Asks Firebase for the device token, then registers it with the server. */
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
                pendingRequestId = eventId?.takeIf { value -> value.isNotBlank() } ?: it.pendingRequestId,
                pendingRefreshed = false
            )
        }
        refresh(silent = true)
    }

    /** Opens the allow or deny screen for one site request. */
    fun reviewRequest(childId: String, requestId: String) {
        _state.update { it.copy(pendingChildId = childId, pendingRequestId = requestId, pendingRefreshed = true) }
    }

    /** Opens the accept or decline dialog for one change request event. */
    fun openChangeRequest(childId: String, eventId: String) {
        _state.update { it.copy(pendingChildId = childId, pendingRequestId = eventId, pendingRefreshed = true) }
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
    private fun handleChildEvents(
        list: List<ChildRecord>,
        filters: ParentAlertFilters = _state.value.alertFilters
    ) {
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
                if (filters.allows(event.kind)) {
                    ParentNotifier.post(
                        getApplication(),
                        "${child.name}: ${event.title()}",
                        event.detail,
                        childId = child.childId,
                        eventId = event.id,
                        kind = event.kind
                    )
                }
                updated = updated + event.id
            }
            writeIds(key, updated)
        }
    }

    fun dismissMessage() {
        _state.update { it.copy(message = null, error = null) }
    }

    /** Redeems a one-time code that adds child places to this family. */
    fun redeemExtraChildCode(rawCode: String, onResult: (Boolean, String?) -> Unit) {
        val token = _state.value.token
        if (token == null) {
            onResult(false, "Link this parent phone first.")
            return
        }
        val code = rawCode.uppercase(Locale.US).filter { it in 'A'..'Z' || it in '0'..'9' }
        if (code.length != 16) {
            onResult(false, "Enter the 16-character extra-child code.")
            return
        }
        if (redeeming) return
        redeeming = true
        viewModelScope.launch {
            try {
                val result = ParentAPI.redeemExtraChildCode(token, code)
                _state.update {
                    it.copy(
                        extraChildren = result.totalExtraChildren,
                        maxChildren = result.maxChildren,
                        childCount = result.childCount
                    )
                }
                val message = when {
                    result.alreadyRedeemed ->
                        "This code was already used for this family. This family can now add up to ${result.maxChildren} children."
                    result.extraChildren == 1 ->
                        "Added 1 extra place. This family can now add up to ${result.maxChildren} children."
                    else ->
                        "Added ${result.extraChildren} extra places. This family can now add up to ${result.maxChildren} children."
                }
                onResult(true, message)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                val apiError = error as? ParentApiError
                if (apiError?.status == 401) {
                    disconnect()
                    onResult(false, "You were signed out. Sign in again with your email and password.")
                } else {
                    onResult(false, error.message ?: "Could not redeem the extra-child code.")
                }
            } finally {
                redeeming = false
            }
        }
    }

    // MARK: - Invite another parent by email

    /** Sends an invitation email. The invitee joins this family by signing up with that email. */
    fun inviteParent(rawEmail: String) {
        val token = _state.value.token ?: return
        val email = cleanEmail(rawEmail) ?: run {
            _state.update { it.copy(inviteError = "Enter a valid email address.", inviteMessage = null) }
            return
        }
        if (_state.value.inviteBusy) return
        _state.update { it.copy(inviteBusy = true, inviteError = null, inviteMessage = null) }
        viewModelScope.launch {
            try {
                val invite = ParentAPI.createInvite(token, email)
                _state.update { current ->
                    if (current.token != token) current
                    else current.copy(
                        inviteBusy = false,
                        inviteError = null,
                        inviteMessage = "Invite sent to ${invite.email.ifBlank { email }}.",
                        invites = if (invite.id.isBlank()) current.invites else listOf(invite) + current.invites.filterNot { it.id == invite.id }
                    )
                }
            } catch (error: CancellationException) {
                _state.update { it.copy(inviteBusy = false) }
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(inviteBusy = false, inviteError = error.message ?: "Could not send the invite.") }
            }
        }
    }

    /** Removes a pending invitation before it is accepted. */
    fun revokeInvite(id: String) {
        val token = _state.value.token ?: return
        if (_state.value.inviteBusy) return
        _state.update { it.copy(inviteBusy = true, inviteError = null, inviteMessage = null) }
        viewModelScope.launch {
            try {
                ParentAPI.revokeInvite(token, id)
                _state.update { current ->
                    if (current.token != token) current
                    else current.copy(
                        inviteBusy = false,
                        inviteMessage = "Invite removed.",
                        invites = current.invites.filterNot { it.id == id }
                    )
                }
            } catch (error: CancellationException) {
                _state.update { it.copy(inviteBusy = false) }
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(inviteBusy = false, inviteError = error.message ?: "Could not remove the invite.") }
            }
        }
    }

    /** Loads pending invitations for this family. */
    fun refreshInvites() {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                val list = ParentAPI.invites(token)
                _state.update { current ->
                    if (current.token != token) current else current.copy(invites = list)
                }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                // The invite list is optional. A failed load keeps the last list.
            }
        }
    }

    fun clearInviteNotice() {
        _state.update { it.copy(inviteError = null, inviteMessage = null) }
    }

    // MARK: - Owner console

    /** The admin email account uses the parent token itself for owner routes. */
    private fun ownerTokenFor(state: State): String? =
        if (state.isOwner) state.token else state.ownerToken

    private fun validOwnerToken(): String? {
        val current = _state.value
        if (current.isOwner) return current.token
        val token = current.ownerToken ?: return null
        if (current.ownerExpiresAt <= System.currentTimeMillis()) {
            expireOwnerSessionIfNeeded()
            return null
        }
        return token
    }

    /** Ends the owner session locally when its expiry time has passed. */
    fun expireOwnerSessionIfNeeded() {
        val current = _state.value
        if (current.isOwner) return
        if (current.ownerToken == null) return
        if (current.ownerExpiresAt > System.currentTimeMillis()) return
        clearOwnerSession("Owner sign-in expired. Sign in again.")
    }

    private fun clearOwnerSession(error: String? = null) {
        SecretStore.remove(appContext, "netlock_parent", "ownerToken")
        prefs.edit().remove("ownerExpiresAt").apply()
        _state.update {
            it.copy(
                ownerToken = null,
                ownerExpiresAt = 0L,
                ownerCodes = emptyList(),
                ownerTotals = OwnerTotals(),
                ownerBusy = false,
                ownerError = error,
                ownerMessage = null,
                lastCreatedOwnerCode = null
            )
        }
    }

    /** Signs in to the owner console. The password is sent once and never saved. */
    fun ownerLogin(password: String) {
        if (password.isEmpty()) {
            _state.update { it.copy(ownerError = "Enter the owner password.") }
            return
        }
        if (_state.value.ownerBusy) return
        _state.update { it.copy(ownerBusy = true, ownerError = null, ownerMessage = null) }
        viewModelScope.launch {
            try {
                val session = ParentAPI.ownerLogin(password)
                if (session.token.isBlank() || session.expiresAt <= System.currentTimeMillis()) {
                    _state.update { it.copy(ownerBusy = false, ownerError = "Could not sign in to the owner console.") }
                    return@launch
                }
                SecretStore.put(appContext, "netlock_parent", "ownerToken", session.token)
                prefs.edit().putLong("ownerExpiresAt", session.expiresAt).apply()
                _state.update {
                    it.copy(
                        ownerToken = session.token,
                        ownerExpiresAt = session.expiresAt,
                        ownerCodes = emptyList(),
                        ownerTotals = OwnerTotals(),
                        ownerError = null,
                        ownerMessage = null,
                        lastCreatedOwnerCode = null
                    )
                }
                loadOwnerCodes(session.token)
            } catch (error: CancellationException) {
                _state.update { it.copy(ownerBusy = false) }
                throw error
            } catch (error: Exception) {
                _state.update {
                    it.copy(ownerBusy = false, ownerError = error.message ?: "Could not sign in to the owner console.")
                }
            }
        }
    }

    fun ownerLogout() {
        if (_state.value.isOwner) {
            // The admin account signs in with the parent session, so closing the
            // console must not end that session or the family link.
            _state.update {
                it.copy(
                    ownerCodes = emptyList(),
                    ownerTotals = OwnerTotals(),
                    ownerBusy = false,
                    ownerError = null,
                    ownerMessage = null,
                    lastCreatedOwnerCode = null
                )
            }
            return
        }
        val token = validOwnerToken()
        clearOwnerSession()
        if (token == null) return
        viewModelScope.launch {
            try {
                ParentAPI.ownerLogout(token)
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                // The token is already forgotten here; the server copy expires on its own.
            }
        }
    }

    fun refreshOwnerCodes() {
        val token = validOwnerToken() ?: return
        if (_state.value.ownerBusy) return
        viewModelScope.launch { loadOwnerCodes(token) }
    }

    private suspend fun loadOwnerCodes(token: String) {
        _state.update { it.copy(ownerBusy = true, ownerError = null) }
        try {
            val page = ParentAPI.ownerCodes(token)
            _state.update { current ->
                if (ownerTokenFor(current) != token) current
                else current.copy(ownerCodes = page.codes, ownerTotals = page.totals, ownerBusy = false)
            }
        } catch (error: CancellationException) {
            _state.update { if (ownerTokenFor(it) == token) it.copy(ownerBusy = false) else it }
            throw error
        } catch (error: Exception) {
            val apiError = error as? ParentApiError
            if (apiError?.status == 401) {
                clearOwnerSession("Owner sign-in expired. Sign in again.")
            } else {
                _state.update { current ->
                    if (ownerTokenFor(current) != token) current
                    else current.copy(ownerBusy = false, ownerError = error.message ?: "Could not load owner codes.")
                }
            }
        }
    }

    fun createOwnerCode(extraChildren: Int, expiresInDays: Int, note: String) {
        val token = validOwnerToken() ?: return
        if (_state.value.ownerBusy) return
        if (extraChildren !in 1..100) {
            _state.update { it.copy(ownerError = "Enter 1 to 100 extra places.") }
            return
        }
        if (expiresInDays !in 1..180) {
            _state.update { it.copy(ownerError = "Enter 1 to 180 days.") }
            return
        }
        _state.update { it.copy(ownerBusy = true, ownerError = null, ownerMessage = null) }
        viewModelScope.launch {
            try {
                val created = ParentAPI.ownerCreateCode(token, extraChildren, expiresInDays, note.trim().take(80))
                if (created.code.isBlank() || created.record.id.isBlank()) {
                    _state.update { it.copy(ownerBusy = false, ownerError = "Could not create the extra-child code.") }
                    return@launch
                }
                _state.update { current ->
                    if (ownerTokenFor(current) != token) current
                    else current.copy(
                        lastCreatedOwnerCode = created.code,
                        ownerCodes = listOf(created.record) + current.ownerCodes.filterNot { it.id == created.record.id },
                        ownerMessage = "Extra-child code created. Copy it now.",
                        ownerError = null,
                        ownerBusy = false
                    )
                }
            } catch (error: CancellationException) {
                _state.update { if (ownerTokenFor(it) == token) it.copy(ownerBusy = false) else it }
                throw error
            } catch (error: Exception) {
                val apiError = error as? ParentApiError
                if (apiError?.status == 401) {
                    clearOwnerSession("Owner sign-in expired. Sign in again.")
                } else {
                    _state.update { current ->
                        if (ownerTokenFor(current) != token) current
                        else current.copy(ownerBusy = false, ownerError = error.message ?: "Could not create the extra-child code.")
                    }
                }
            }
        }
    }

    fun revokeOwnerCode(id: String) {
        val token = validOwnerToken() ?: return
        if (_state.value.ownerBusy) return
        _state.update { it.copy(ownerBusy = true, ownerError = null, ownerMessage = null) }
        viewModelScope.launch {
            try {
                val record = ParentAPI.ownerRevokeCode(token, id)
                _state.update { current ->
                    if (ownerTokenFor(current) != token) current
                    else current.copy(
                        ownerCodes = current.ownerCodes.map { if (it.id == record.id) record else it },
                        ownerMessage = "Code revoked.",
                        ownerError = null,
                        ownerBusy = false
                    )
                }
            } catch (error: CancellationException) {
                _state.update { if (ownerTokenFor(it) == token) it.copy(ownerBusy = false) else it }
                throw error
            } catch (error: Exception) {
                val apiError = error as? ParentApiError
                if (apiError?.status == 401) {
                    clearOwnerSession("Owner sign-in expired. Sign in again.")
                } else {
                    _state.update { current ->
                        if (ownerTokenFor(current) != token) current
                        else current.copy(ownerBusy = false, ownerError = error.message ?: "Could not revoke the extra-child code.")
                    }
                }
            }
        }
    }

    /** Clears the one-time code and notices when the Owner screen closes. */
    fun closeOwnerConsole() {
        _state.update { it.copy(lastCreatedOwnerCode = null, ownerError = null, ownerMessage = null) }
    }

    fun dismissCreatedOwnerCode() {
        _state.update { it.copy(lastCreatedOwnerCode = null, ownerMessage = null) }
    }

    /** Removes every other parent phone from this family. This phone stays linked. */
    fun resetOtherParents(onResult: (Boolean, String?) -> Unit) {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                val removed = ParentAPI.resetOtherParents(token)
                val text = if (removed == 1) "1 other parent phone was removed." else "$removed other parent phones were removed."
                _state.update { it.copy(message = text) }
                onResult(true, null)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                onResult(false, error.message ?: "Could not reset the other parent links.")
            }
        }
    }

    /** Saves which child alerts notify this phone. */
    fun setAlertFilters(filters: ParentAlertFilters) {
        val token = _state.value.token ?: return
        _state.update { it.copy(alertFilters = filters) }
        ParentAlertFiltersStore.save(appContext, filters)
        viewModelScope.launch {
            try {
                val saved = ParentAPI.saveAlertFilters(token, filters)
                ParentAlertFiltersStore.save(appContext, saved)
                _state.update { it.copy(alertFilters = saved) }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not save the alert filters.") }
            }
        }
    }

    /** Saves a copy of this child's settings on the server. */
    fun backupSettings(childId: String) {
        val token = _state.value.token ?: return
        val child = _state.value.children.firstOrNull { it.childId == childId } ?: return
        val name = "Backup ${child.backups.size + 1}"
        viewModelScope.launch {
            try {
                val result = ParentAPI.backupSettings(token, childId, name)
                replace(childId) { it.copy(backups = result.backups) }
                _state.update { it.copy(message = "Settings backup saved.") }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not save the backup.") }
            }
        }
    }

    /** Restores an earlier settings backup and applies it on the child phone. */
    fun restoreSettings(childId: String, backupId: String) {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            try {
                val result = ParentAPI.restoreSettings(token, childId, backupId)
                pendingSettings.remove(childId)
                replace(childId) { it.copy(settings = result.settings, backups = result.backups) }
                _state.update { it.copy(message = "Settings restored. The child phone gets them on its next sync.") }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not restore the backup.") }
            }
        }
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

    fun claimCode(rawCode: String, fromChildId: String? = null) {
        val code = rawCode.uppercase().replace(Regex("[^A-Z0-9]"), "")
        if (code.length != 8) {
            _state.update { it.copy(error = "Enter the 8-character code shown on the child phone.") }
            return
        }
        val current = _state.value
        if (current.isSaving) return
        val source = fromChildId?.takeIf { id -> current.children.any { it.childId == id } }
        claiming = true
        _state.update { it.copy(isSaving = true, error = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.claimCode(code, current.parentName, current.token, source)
                SecretStore.put(appContext, "netlock_parent", "token", result.token)
                val merged = ((result.children ?: current.children) + listOfNotNull(result.child)).distinctBy { it.childId }
                merged.forEach(::seedIfNeeded)
                prefs.edit().putString("cachedChildren", ParentAPI.encodeChildren(merged)).apply()
                claiming = false
                _state.update {
                    it.copy(
                        token = result.token,
                        children = merged,
                        viewed = loadViewed(merged),
                        isSaving = savingChildren.isNotEmpty(),
                        message = "Child phone linked",
                        isOffline = false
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

    // MARK: - Email account

    private fun cleanEmail(raw: String): String? {
        val email = raw.trim().lowercase(Locale.US)
        if (email.length !in 3..254) return null
        val at = email.indexOf('@')
        val dot = email.lastIndexOf('.')
        if (at <= 0 || dot <= at + 1 || dot == email.lastIndex) return null
        if (email.any { it.isWhitespace() }) return null
        return email
    }

    /** Clears the sign-in, verify and reset screens. */
    fun clearAuth() {
        _state.update {
            it.copy(
                authBusy = false,
                authStep = AuthStep.IDLE,
                authEmail = "",
                authError = null,
                authNotice = null
            )
        }
    }

    private fun authFail(message: String) {
        _state.update { it.copy(authBusy = false, authError = message, authNotice = null) }
    }

    /** Makes a new account. When this phone is already linked, the account joins that family. */
    fun signUp(rawEmail: String, password: String, name: String = "") {
        val email = cleanEmail(rawEmail) ?: return authFail("Enter a valid email address.")
        if (password.length < 8) return authFail("Use at least 8 characters for the password.")
        if (_state.value.authBusy) return
        _state.update { it.copy(authBusy = true, authError = null, authNotice = null) }
        viewModelScope.launch {
            try {
                ParentAPI.signup(email, password, name.trim(), _state.value.token)
                _state.update {
                    it.copy(
                        authBusy = false,
                        authStep = AuthStep.VERIFY,
                        authEmail = email,
                        authError = null,
                        authNotice = "We sent a 6-digit code to $email. It lasts 10 minutes."
                    )
                }
            } catch (error: CancellationException) {
                _state.update { it.copy(authBusy = false) }
                throw error
            } catch (error: Exception) {
                authFail(error.message ?: "Could not make the account.")
            }
        }
    }

    /** Signs in with the email and password. An unverified email moves to the verify step. */
    fun signIn(rawEmail: String, password: String) {
        val email = cleanEmail(rawEmail) ?: return authFail("Enter a valid email address.")
        if (password.isEmpty()) return authFail("Enter your password.")
        if (_state.value.authBusy) return
        _state.update { it.copy(authBusy = true, authError = null, authNotice = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.login(email, password)
                completeAuth(result, "Signed in", email)
            } catch (error: CancellationException) {
                _state.update { it.copy(authBusy = false) }
                throw error
            } catch (error: Exception) {
                val apiError = error as? ParentApiError
                if (apiError != null && apiError.status == 403 &&
                    apiError.body?.optBoolean("verifyRequired", false) == true
                ) {
                    _state.update {
                        it.copy(
                            authBusy = false,
                            authStep = AuthStep.VERIFY,
                            authEmail = email,
                            authError = null,
                            authNotice = "Verify your email first. We sent a new code."
                        )
                    }
                } else {
                    authFail(error.message ?: "Could not sign in.")
                }
            }
        }
    }

    /** Confirms the email account with the 6-digit code from the email. */
    fun verifyEmail(rawCode: String) {
        val code = rawCode.filter { it.isDigit() }.take(6)
        if (code.length != 6) return authFail("Enter the 6-digit code from the email.")
        val email = _state.value.authEmail
        if (email.isBlank()) return authFail("Enter your email address again.")
        if (_state.value.authBusy) return
        _state.update { it.copy(authBusy = true, authError = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.verifyEmail(email, code)
                completeAuth(result, "Email verified", email)
            } catch (error: CancellationException) {
                _state.update { it.copy(authBusy = false) }
                throw error
            } catch (error: Exception) {
                authFail(error.message ?: "Could not verify the email.")
            }
        }
    }

    /** Sends a new verify code to the email shown on the verify step. */
    fun resendCode() {
        val email = _state.value.authEmail
        if (email.isBlank()) return authFail("Enter your email address again.")
        if (_state.value.authBusy) return
        _state.update { it.copy(authBusy = true, authError = null) }
        viewModelScope.launch {
            try {
                ParentAPI.resendCode(email)
                _state.update {
                    it.copy(
                        authBusy = false,
                        authError = null,
                        authNotice = "If that email has an account that still needs verifying, a new code is on its way."
                    )
                }
            } catch (error: CancellationException) {
                _state.update { it.copy(authBusy = false) }
                throw error
            } catch (error: Exception) {
                authFail(error.message ?: "Could not send a new code.")
            }
        }
    }

    /** Asks the server for a password reset code. The answer is always the same. */
    fun requestPasswordReset(rawEmail: String) {
        val email = cleanEmail(rawEmail) ?: return authFail("Enter a valid email address.")
        if (_state.value.authBusy) return
        _state.update { it.copy(authBusy = true, authError = null, authNotice = null) }
        viewModelScope.launch {
            try {
                ParentAPI.requestReset(email)
                _state.update {
                    it.copy(
                        authBusy = false,
                        authStep = AuthStep.RESET,
                        authEmail = email,
                        authError = null,
                        authNotice = "If that email has an account, we sent a 6-digit code. It lasts 10 minutes."
                    )
                }
            } catch (error: CancellationException) {
                _state.update { it.copy(authBusy = false) }
                throw error
            } catch (error: Exception) {
                authFail(error.message ?: "Could not send the reset code.")
            }
        }
    }

    /** Sets a new password with the reset code. This also signs in this phone. */
    fun resetPassword(rawCode: String, newPassword: String) {
        val code = rawCode.filter { it.isDigit() }.take(6)
        if (code.length != 6) return authFail("Enter the 6-digit code from the email.")
        if (newPassword.length < 8) return authFail("Use at least 8 characters for the new password.")
        val email = _state.value.authEmail
        if (email.isBlank()) return authFail("Enter your email address again.")
        if (_state.value.authBusy) return
        _state.update { it.copy(authBusy = true, authError = null) }
        viewModelScope.launch {
            try {
                val result = ParentAPI.confirmReset(email, code, newPassword)
                completeAuth(result, "Password changed. You are signed in.", email)
            } catch (error: CancellationException) {
                _state.update { it.copy(authBusy = false) }
                throw error
            } catch (error: Exception) {
                authFail(error.message ?: "Could not change the password.")
            }
        }
    }

    /** Saves the token from sign-in, verify or reset, then loads the family. */
    private suspend fun completeAuth(result: AuthResult, message: String, email: String) {
        if (result.token.isBlank()) {
            authFail("Could not sign in. Try again.")
            return
        }
        SecretStore.put(appContext, "netlock_parent", "token", result.token)
        val list = result.children
        list.forEach(::seedIfNeeded)
        prefs.edit()
            .putString("cachedChildren", ParentAPI.encodeChildren(list))
            .putString("accountEmail", email)
            .apply()
        _state.update {
            it.copy(
                token = result.token,
                accountEmail = email,
                children = list,
                viewed = loadViewed(list),
                isSaving = savingChildren.isNotEmpty(),
                isOffline = false,
                message = message,
                authBusy = false,
                authStep = AuthStep.IDLE,
                authEmail = "",
                authError = null,
                authNotice = null
            )
        }
        registerPushNow(result.token)
        refresh(silent = true)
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

    /** Sets a new 6-digit parent PIN on the child phone. */
    fun setChildPin(childId: String, pin: String) {
        val token = _state.value.token ?: return
        if (pin.length != 6 || !pin.all { it.isDigit() }) return
        viewModelScope.launch {
            try {
                ParentAPI.setChildPin(token, childId, pin)
                _state.update { it.copy(message = "PIN change sent. It applies when the child phone next syncs.") }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                _state.update { it.copy(error = error.message ?: "Could not change the child PIN.") }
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

    /**
     * Accepts or declines a change request event the child phone sent. Accept
     * also applies the requested setting change when the event names one.
     */
    fun answerEventRequest(childId: String, eventId: String, allow: Boolean) {
        val token = _state.value.token ?: return
        viewModelScope.launch {
            val child = _state.value.children.firstOrNull { it.childId == childId }
            val event = child?.events?.firstOrNull { it.id == eventId }
            if (child == null || event == null) {
                _state.update { it.copy(error = "That request is not on this phone any more.") }
                return@launch
            }
            try {
                if (allow) {
                    val updated = applyKnownChange(child.settings, event)
                    if (updated != null) {
                        try {
                            val saved = ParentAPI.updateSettings(token, childId, updated, quiet = true)
                            replace(childId) { it.copy(settings = saved) }
                        } catch (error: CancellationException) {
                            throw error
                        } catch (error: Exception) {
                            val apiError = error as? ParentApiError
                            if (apiError?.status == 409) {
                                refresh(silent = true)
                                _state.update {
                                    it.copy(error = "These settings changed on another parent phone. The latest settings are now shown.")
                                }
                                return@launch
                            }
                            if (apiError?.status == 401) {
                                disconnect()
                                return@launch
                            }
                            _state.update { it.copy(error = error.message ?: "Could not apply the settings.") }
                            return@launch
                        }
                    }
                }
                val answered = try {
                    ParentAPI.answerEventRequest(token, childId, eventId, allow)
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    val apiError = error as? ParentApiError
                    if (apiError?.status == 409) {
                        refresh(silent = true)
                        _state.update { it.copy(error = "This request was already answered.") }
                        return@launch
                    }
                    throw error
                }
                replace(childId) { current ->
                    current.copy(events = current.events.map { if (it.id == eventId) answered else it })
                }
                refresh(silent = true)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if ((error as? ParentApiError)?.status == 401) {
                    disconnect()
                    return@launch
                }
                _state.update { it.copy(error = error.message ?: "Could not answer the request.") }
                refresh(silent = true)
            }
        }
    }

    /** Applies a structured change, or the text of an older request event. */
    private fun applyKnownChange(settings: ChildSettings, event: ChildEvent): ChildSettings? {
        val change = event.change
        if (change != null) {
            val key = change.key.trim().lowercase()
            val value = change.value.trim().lowercase()
            val flag: Boolean? = when (value) {
                "true", "1", "on", "yes" -> true
                "false", "0", "off", "no" -> false
                else -> null
            }
            val number = value.toIntOrNull()
            val updated: ChildSettings? = when (key) {
                "adultfilter" -> flag?.let { settings.copy(adultFilter = it) }
                "gamblingfilter" -> flag?.let { settings.copy(gamblingFilter = it) }
                "skinmask" -> flag?.let { settings.copy(skinMask = it) }
                "filtervpn" -> flag?.let { settings.copy(filterVpn = it) }
                "safesearch" -> flag?.let { settings.copy(safeSearch = it) }
                "allowothervpn" -> flag?.let { settings.copy(allowOtherVPN = it) }
                "paused" -> flag?.let { settings.copy(paused = it) }
                "scheduleon" -> flag?.let { settings.copy(scheduleOn = it) }
                "schedulestart" -> number?.let { settings.copy(scheduleStart = it) }
                "scheduleend" -> number?.let { settings.copy(scheduleEnd = it) }
                "quieton" -> flag?.let { settings.copy(quietOn = it) }
                "quietstart" -> number?.let { settings.copy(quietStart = it) }
                "quietend" -> number?.let { settings.copy(quietEnd = it) }
                "dailylimit" -> number?.let { settings.copy(dailyLimit = it) }
                "keepessentials" -> flag?.let { settings.copy(keepEssentials = it) }
                "denyremoval" -> flag?.let { settings.copy(denyRemoval = it) }
                "denyinstalls" -> flag?.let { settings.copy(denyInstalls = it) }
                "parentonly" -> flag?.let { settings.copy(parentOnly = it) }
                "appslocked" -> flag?.let { settings.copy(appsLocked = it) }
                else -> null
            }
            if (updated != null) return if (updated != settings) updated else null
            if (key.isNotEmpty()) return null
        }
        val text = event.detail.lowercase()
        val updated = when {
            text.contains("turn off adult content") -> settings.copy(adultFilter = false)
            text.contains("turn off gambling") -> settings.copy(gamblingFilter = false)
            text.contains("turn on gambling") -> settings.copy(gamblingFilter = true)
            text.contains("turn off the skin filter") -> settings.copy(skinMask = false)
            text.contains("turn off the filter vpn") -> settings.copy(filterVpn = false)
            text.contains("allow other vpns") -> settings.copy(allowOtherVPN = !settings.allowOtherVPN)
            text.contains("pause restrictions") -> settings.copy(paused = true)
            text.contains("turn off the schedule") -> settings.copy(scheduleOn = false)
            text.contains("turn off the daily limit") -> settings.copy(dailyLimit = 0)
            text.contains("turn off quiet hours") || text.contains("turn off bedtime") -> settings.copy(quietOn = false)
            text.contains("allow new app installs") -> settings.copy(denyInstalls = false)
            text.contains("allow netlock to be deleted") -> settings.copy(denyRemoval = false)
            else -> null
        }
        return if (updated != null && updated != settings) updated else null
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
        SecretStore.remove(appContext, "netlock_parent", "token")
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
            .remove("cachedChildren")
            .remove("accountEmail")
            .putBoolean("pushRegistered", false)
            .putString("registeredPush", null)
            .apply()
        _state.update { clearedParentState(it, "You are signed out. Sign in again with your email and password.") }
    }

    private fun clearLocal(message: String) {
        SecretStore.remove(appContext, "netlock_parent", "token")
        prefs.edit()
            .remove("cachedChildren")
            .putBoolean("pushRegistered", false)
            .putString("registeredPush", null)
            .apply()
        _state.update { clearedParentState(it, message) }
    }

    /** Drops the parent link but keeps a separate owner console session. */
    private fun clearedParentState(current: State, message: String): State = State(
        parentName = current.parentName,
        message = message,
        ownerToken = current.ownerToken,
        ownerExpiresAt = current.ownerExpiresAt,
        ownerCodes = current.ownerCodes,
        ownerTotals = current.ownerTotals,
        ownerError = current.ownerError,
        ownerMessage = current.ownerMessage,
        lastCreatedOwnerCode = current.lastCreatedOwnerCode
    )

    /** Clears all local parent data after a factory reset on this phone. */
    fun resetLocalState() {
        pendingSettings.clear()
        savingChildren.clear()
        claiming = false
        redeeming = false
        SecretStore.remove(appContext, "netlock_parent", "ownerToken")
        prefs.edit().clear().apply()
        _state.value = State(parentName = defaultParentName)
    }

    private fun replace(childId: String, change: (ChildRecord) -> ChildRecord) {
        _state.update { current ->
            current.copy(
                children = current.children.map { if (it.childId == childId) change(it) else it }
            )
        }
    }
}
