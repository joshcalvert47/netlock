package com.joshc.netlock.parent

import android.content.Intent
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Apps
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.Casino
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Dns
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.ExitToApp
import androidx.compose.material.icons.rounded.HourglassEmpty
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.PanTool
import androidx.compose.material.icons.rounded.PauseCircle
import androidx.compose.material.icons.rounded.People
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Public
import androidx.compose.material.icons.rounded.QrCodeScanner
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material.icons.rounded.VpnKey
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.core.app.NotificationManagerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.delay
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.ui.CardGroup
import com.joshc.netlock.ui.CardRow
import com.joshc.netlock.ui.DetailTopBar
import com.joshc.netlock.ui.CardToggle
import com.joshc.netlock.ui.GlassButton
import com.joshc.netlock.ui.NoticeCard
import com.joshc.netlock.ui.QrCodeImage
import com.joshc.netlock.ui.QrScanner
import com.joshc.netlock.ui.RadiusCard
import com.joshc.netlock.ui.RadiusMedium
import com.joshc.netlock.ui.RadiusSmall
import com.joshc.netlock.ui.SectionCard
import com.joshc.netlock.ui.StatusBadge
import com.joshc.netlock.ui.StatusRow
import com.joshc.netlock.ui.SymbolTile
import com.joshc.netlock.ui.NetlockTheme
import com.joshc.netlock.ui.palette
import com.joshc.netlock.ui.pressable
import java.text.DateFormat
import java.util.Date
import java.util.Locale

@Composable
fun ParentApp(
    model: ParentModel,
    protectPhone: Boolean = false,
    startOnProtection: Boolean = false,
    onProtectPhoneChange: ((Boolean) -> Unit)? = null,
    onResetPhone: (() -> Unit)? = null,
    phoneProtectionContent: (@Composable () -> Unit)? = null
) {
    val state by model.state.collectAsStateWithLifecycle()
    val hasProtectionTab = protectPhone && phoneProtectionContent != null

    // Parent mode needs a signed-in email account. No other screen opens first.
    if (!state.isSignedIn) {
        NetlockTheme {
            ParentBackdrop {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .statusBarsPadding()
                        .imePadding()
                        .verticalScroll(rememberScrollState())
                        .padding(20.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    Text(
                        "Netlock",
                        fontSize = 26.sp,
                        fontWeight = FontWeight.Bold,
                        color = palette.ink
                    )
                    Text(
                        "Sign in with your parent account to use the parent mode.",
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.ink
                    )
                    ParentAuthContent(
                        model = model,
                        state = state,
                        initialMode = ParentAuthMode.SIGN_IN,
                        allowModeSwitch = true
                    )
                }
            }
        }
        return
    }

    NetlockTheme {
        Box(Modifier.fillMaxSize()) {
            run {
                var tab by remember { mutableStateOf(if (startOnProtection && hasProtectionTab) ParentTab.PROTECTION else ParentTab.CHILDREN) }
                var openChildId by remember { mutableStateOf<String?>(null) }
                var showAdd by remember { mutableStateOf(false) }
                // The parent dashboard shows even before a family is linked.
                // Linking opens on demand from the empty dashboard or Settings.
                var showConnect by remember { mutableStateOf(false) }
                LaunchedEffect(state.token) {
                    if (state.token != null) showConnect = false
                }
                // Hide the protection tab again when this phone stops being filtered.
                LaunchedEffect(hasProtectionTab, startOnProtection) {
                    if (!hasProtectionTab && tab == ParentTab.PROTECTION) tab = ParentTab.CHILDREN
                }
                // Turning protection on from Settings opens the Protection tab so
                // setup and controls are right there.
                var wasProtected by remember { mutableStateOf(protectPhone) }
                LaunchedEffect(protectPhone) {
                    if (protectPhone && !wasProtected && hasProtectionTab) tab = ParentTab.PROTECTION
                    wasProtected = protectPhone
                }

                // Tapping a push notification opens the request screen for an open
                // site request, or the child page for any other event. Wait for
                // the refresh that follows the tap, so the cached child list
                // cannot make the app skip the request screen.
                LaunchedEffect(state.pendingChildId, state.pendingRequestId, state.children, state.pendingRefreshed) {
                    val target = state.pendingChildId ?: return@LaunchedEffect
                    if (!state.pendingRefreshed) return@LaunchedEffect
                    val child = state.children.firstOrNull { it.childId == target }
                    if (child == null) {
                        model.clearPendingRequest()
                        model.clearPendingChild()
                        return@LaunchedEffect
                    }
                    val requestId = state.pendingRequestId
                    val isOpenRequest = requestId != null && child.requests.any { it.id == requestId && it.isOpen }
                    val isChangeRequest = requestId != null && child.events.any { it.id == requestId && it.kind == "request" }
                    if (!isOpenRequest && !isChangeRequest) {
                        openChildId = target
                        model.clearPendingRequest()
                        model.clearPendingChild()
                    }
                }

                // System swipe back returns to the children page, or leaves the link screen.
                BackHandler(enabled = (tab != ParentTab.CHILDREN || showConnect) && !showAdd) {
                    if (showConnect) showConnect = false else tab = ParentTab.CHILDREN
                }

                // Children check for changes every 15 seconds while the app is open.
                LaunchedEffect(state.token) {
                    while (true) {
                        delay(120_000)
                        model.refresh(silent = true)
                    }
                }
                LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
                    model.refresh(silent = state.children.isNotEmpty())
                }

                ParentBackdrop {
                    Column(
                        Modifier
                            .fillMaxSize()
                            .statusBarsPadding()
                            .imePadding()
                    ) {
                        Box(Modifier.fillMaxWidth().weight(1f)) {
                            if (showConnect) {
                                ConnectScreen(
                                    model = model,
                                    state = state,
                                    onBack = {
                                        model.clearAuth()
                                        showConnect = false
                                    }
                                )
                            } else when (tab) {
                                ParentTab.CHILDREN -> ChildrenPage(
                                    state = state,
                                    onRefresh = { model.refresh(silent = state.children.isNotEmpty()) },
                                    onAddChild = { if (state.token != null) showAdd = true },
                                    onConnectFamily = { model.clearAuth(); showConnect = true },
                                    onOpenChild = { openChildId = it }
                                )

                                ParentTab.ALERTS -> AlertsPage(
                                    state = state,
                                    onRefresh = { model.refresh(silent = state.children.isNotEmpty()) },
                                    onViewed = model::markAllViewed,
                                    onUnlink = model::unlink,
                                    onReviewRequest = model::reviewRequest,
                                    onOpenChange = model::openChangeRequest,
                                    onOpenChild = { openChildId = it }
                                )

                                ParentTab.PROTECTION -> phoneProtectionContent?.invoke()

                                ParentTab.SETTINGS -> SettingsPage(
                                    model = model,
                                    state = state,
                                    onRefresh = { model.refresh(silent = state.children.isNotEmpty()) },
                                    onSaveName = model::setParentName,
                                    onDisconnect = model::disconnect,
                                    onDismissMessage = model::dismissMessage,
                                    onDeleteFamily = model::deleteFamily,
                                    onRedeemCode = model::redeemExtraChildCode,
                                    onOwnerLogin = model::ownerLogin,
                                    onOwnerLogout = model::ownerLogout,
                                    onOwnerRefresh = model::refreshOwnerCodes,
                                    onOwnerCreate = model::createOwnerCode,
                                    onOwnerRevoke = model::revokeOwnerCode,
                                    onOwnerExpire = model::expireOwnerSessionIfNeeded,
                                    onOwnerDismissCode = model::dismissCreatedOwnerCode,
                                    onOwnerClose = model::closeOwnerConsole,
                                    onResetParents = model::resetOtherParents,
                                    onSetAlertFilters = model::setAlertFilters,
                                    onRegisterPush = model::registerPush,
                                    protectPhone = protectPhone,
                                    onProtectPhoneChange = onProtectPhoneChange,
                                    onConnectFamily = { model.clearAuth(); showConnect = true },
                                    onResetPhone = onResetPhone
                                )
                            }
                        }
                        ParentTabBar(
                            current = tab,
                            hasAlerts = state.hasUnseenAlerts || state.openRequests > 0,
                            showProtection = hasProtectionTab,
                            onSelect = { tab = it }
                        )
                    }
                }

                val reviewChildId = state.pendingChildId
                val reviewRequestId = state.pendingRequestId
                val reviewIsOpen = reviewChildId != null && reviewRequestId != null &&
                    state.children.firstOrNull { it.childId == reviewChildId }
                        ?.requests?.any { it.id == reviewRequestId && it.isOpen } == true
                if (reviewChildId != null && reviewRequestId != null && reviewIsOpen) {
                    RequestReviewScreen(
                        model = model,
                        state = state,
                        childId = reviewChildId,
                        requestId = reviewRequestId,
                        onClose = {
                            model.clearPendingRequest()
                            model.clearPendingChild()
                        }
                    )
                }

                val changeChild = state.children.firstOrNull { it.childId == reviewChildId }
                val changeEvent = changeChild?.events?.firstOrNull {
                    it.id == reviewRequestId && it.kind == "request"
                }
                if (changeChild != null && changeEvent != null) {
                    ChangeRequestDialog(
                        model = model,
                        state = state,
                        child = changeChild,
                        event = changeEvent,
                        onClose = {
                            model.clearPendingRequest()
                            model.clearPendingChild()
                        }
                    )
                }

                val openChild = state.children.firstOrNull { it.childId == openChildId }
                if (openChild != null) {
                    ChildDetailScreen(
                        model = model,
                        state = state,
                        child = openChild,
                        onClose = { openChildId = null }
                    )
                } else if (openChildId != null) {
                    // The child was unlinked or removed by another phone.
                    LaunchedEffect(openChildId) { openChildId = null }
                }

                if (showAdd && state.token != null) {
                    AddChildSheet(
                        state = state,
                        onCancel = {
                            showAdd = false
                            model.dismissMessage()
                        },
                        onClaim = { code, fromChildId -> model.claimCode(code, fromChildId) },
                        onLinked = { showAdd = false }
                    )
                }

                val dialogText = state.error ?: state.message
                if (!showAdd && dialogText != null) {
                    AlertDialog(
                        onDismissRequest = model::dismissMessage,
                        title = { Text(if (state.message != null) "Netlock" else "Something went wrong") },
                        text = { Text(dialogText) },
                        confirmButton = {
                            TextButton(onClick = model::dismissMessage) { Text("OK") }
                        }
                    )
                }
            }
        }
    }
}

// MARK: - Connect screen

private enum class ParentAuthMode { SIGN_IN, CREATE, RESET_REQUEST }

@Composable
private fun ConnectScreen(
    model: ParentModel,
    state: ParentModel.State,
    onBack: () -> Unit
) {
    ParentDetailScreen(
        symbol = Icons.Rounded.Link,
        title = "Connect a family",
        subtitle = "Sign in or create an account",
        isBusy = state.isSaving,
        onBack = onBack,
        insets = false
    ) {
                Text(
                    "Sign in or create a parent account first. After that you can add a child phone with the 8-character code from it.",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.body
                )

                ParentAuthContent(
                    model = model,
                    state = state,
                    initialMode = ParentAuthMode.SIGN_IN,
                    allowModeSwitch = true
                )

                Text(
                    "Both phones use the same server. Each family can only see and change its own children.",
                    fontSize = 12.sp,
                    color = palette.body
                )
    }
}

/** Sign in, create account, verify email and forgot password. Shared by the connect page and Settings. */
@Composable
private fun ParentAuthContent(
    model: ParentModel,
    state: ParentModel.State,
    initialMode: ParentAuthMode,
    allowModeSwitch: Boolean
) {
    val p = palette
    var mode by remember { mutableStateOf(initialMode) }
    var email by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var newPassword by remember { mutableStateOf("") }
    val busy = state.authBusy

    when (state.authStep) {
        AuthStep.VERIFY -> CardGroup(
            title = "Verify your email",
            footer = "Enter the 6-digit code we sent to ${state.authEmail}. The code lasts 10 minutes."
        ) {
            state.authNotice?.let {
                Text(it, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.body)
            }
            OutlinedTextField(
                value = code,
                onValueChange = { raw -> code = raw.filter { it.isDigit() }.take(6) },
                label = { Text("6-digit code") },
                singleLine = true,
                textStyle = androidx.compose.ui.text.TextStyle(
                    fontSize = 24.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    textAlign = TextAlign.Center,
                    color = p.ink
                ),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.fillMaxWidth()
            )
            state.authError?.let {
                Text(it, color = p.red, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            }
            GlassButton(
                text = "Verify Email",
                onClick = { model.verifyEmail(code) },
                enabled = code.length == 6 && !busy,
                busy = busy
            )
            GlassButton(
                text = "Resend Code",
                onClick = { model.resendCode() },
                prominent = false,
                enabled = !busy
            )
            if (allowModeSwitch) {
                TextButton(onClick = {
                    code = ""
                    model.clearAuth()
                }) { Text("Use a different email") }
            }
        }

        AuthStep.RESET -> CardGroup(
            title = "Reset password",
            footer = "Enter the 6-digit code we sent to ${state.authEmail} and choose a new password."
        ) {
            state.authNotice?.let {
                Text(it, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.body)
            }
            OutlinedTextField(
                value = code,
                onValueChange = { raw -> code = raw.filter { it.isDigit() }.take(6) },
                label = { Text("6-digit code") },
                singleLine = true,
                textStyle = androidx.compose.ui.text.TextStyle(
                    fontSize = 24.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    textAlign = TextAlign.Center,
                    color = p.ink
                ),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.fillMaxWidth()
            )
            OutlinedTextField(
                value = newPassword,
                onValueChange = { newPassword = it.take(128) },
                label = { Text("New password") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                modifier = Modifier.fillMaxWidth()
            )
            state.authError?.let {
                Text(it, color = p.red, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            }
            GlassButton(
                text = "Reset Password",
                onClick = { model.resetPassword(code, newPassword) },
                enabled = code.length == 6 && newPassword.length >= 8 && !busy,
                busy = busy
            )
            if (allowModeSwitch) {
                TextButton(onClick = {
                    code = ""
                    newPassword = ""
                    mode = ParentAuthMode.SIGN_IN
                    model.clearAuth()
                }) { Text("Back to Sign In") }
            }
        }

        AuthStep.IDLE -> {
            if (allowModeSwitch) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    GlassButton(
                        text = "Sign In",
                        onClick = {
                            mode = ParentAuthMode.SIGN_IN
                            model.clearAuth()
                        },
                        modifier = Modifier.weight(1f),
                        prominent = mode == ParentAuthMode.SIGN_IN
                    )
                    GlassButton(
                        text = "Create Account",
                        onClick = {
                            mode = ParentAuthMode.CREATE
                            model.clearAuth()
                        },
                        modifier = Modifier.weight(1f),
                        prominent = mode == ParentAuthMode.CREATE
                    )
                }
            }
            when (mode) {
                ParentAuthMode.SIGN_IN -> CardGroup(
                    title = "Sign in",
                    footer = "Use the email and password for this family. Up to 5 parent phones can be signed in."
                ) {
                    OutlinedTextField(
                        value = email,
                        onValueChange = { email = it.trim().take(254) },
                        label = { Text("Email") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = password,
                        onValueChange = { password = it.take(128) },
                        label = { Text("Password") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        modifier = Modifier.fillMaxWidth()
                    )
                    state.authError?.let {
                        Text(it, color = p.red, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    }
                    GlassButton(
                        text = "Sign In",
                        onClick = { model.signIn(email, password) },
                        enabled = email.isNotBlank() && password.isNotEmpty() && !busy,
                        busy = busy
                    )
                    TextButton(onClick = {
                        password = ""
                        mode = ParentAuthMode.RESET_REQUEST
                        model.clearAuth()
                    }) { Text("Forgot password?") }
                }

                ParentAuthMode.CREATE -> CardGroup(
                    title = "Create account",
                    footer = if (state.token != null) {
                        "This account joins the family on this phone. Another parent phone then signs in with the same email and password."
                    } else {
                        "We send a 6-digit code to this email to verify it. After that you can add a child phone with its code."
                    }
                ) {
                    OutlinedTextField(
                        value = email,
                        onValueChange = { email = it.trim().take(254) },
                        label = { Text("Email") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = name,
                        onValueChange = { name = it.take(60) },
                        label = { Text("Your name (optional)") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = password,
                        onValueChange = { password = it.take(128) },
                        label = { Text("Password (at least 8 characters)") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        modifier = Modifier.fillMaxWidth()
                    )
                    state.authError?.let {
                        Text(it, color = p.red, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    }
                    GlassButton(
                        text = "Create Account",
                        onClick = { model.signUp(email, password, name) },
                        enabled = email.isNotBlank() && password.length >= 8 && !busy,
                        busy = busy
                    )
                }

                ParentAuthMode.RESET_REQUEST -> CardGroup(
                    title = "Forgot password",
                    footer = "We send a 6-digit code to the email on the account. If the email has no account, nothing is sent."
                ) {
                    OutlinedTextField(
                        value = email,
                        onValueChange = { email = it.trim().take(254) },
                        label = { Text("Email") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                        modifier = Modifier.fillMaxWidth()
                    )
                    state.authError?.let {
                        Text(it, color = p.red, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    }
                    GlassButton(
                        text = "Send Reset Code",
                        onClick = { model.requestPasswordReset(email) },
                        enabled = email.isNotBlank() && !busy,
                        busy = busy
                    )
                    TextButton(onClick = {
                        mode = ParentAuthMode.SIGN_IN
                        model.clearAuth()
                    }) { Text("Back to Sign In") }
                }
            }
        }
    }
}

/** Makes an account for a family that is already linked on this phone. */
@Composable
private fun CreateAccountDialog(
    model: ParentModel,
    state: ParentModel.State,
    onClose: () -> Unit
) {
    var wasActive by remember { mutableStateOf(false) }
    LaunchedEffect(state.authStep) {
        if (state.authStep != AuthStep.IDLE) {
            wasActive = true
        } else if (wasActive) {
            wasActive = false
            onClose()
        }
    }
    Dialog(
        onDismissRequest = {
            if (!state.authBusy) {
                model.clearAuth()
                onClose()
            }
        },
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        ParentDetailScreen(
            symbol = Icons.Rounded.Person,
            title = "Create Account",
            subtitle = "For this family",
            isBusy = state.authBusy,
            onBack = {
                if (!state.authBusy) {
                    model.clearAuth()
                    onClose()
                }
            }
        ) {
            ParentAuthContent(
                model = model,
                state = state,
                initialMode = ParentAuthMode.CREATE,
                allowModeSwitch = false
            )
        }
    }
}

// MARK: - Children

@Composable
private fun ChildrenPage(
    state: ParentModel.State,
    onRefresh: () -> Unit,
    onAddChild: () -> Unit,
    onConnectFamily: (() -> Unit)?,
    onOpenChild: (String) -> Unit
) {
    val subtitle = when (val count = state.children.size) {
        0 -> "No children linked"
        1 -> "1 child linked"
        else -> "$count children linked"
    }
    ParentScreen(
        symbol = Icons.Rounded.People,
        title = "Netlock",
        subtitle = subtitle,
        isBusy = state.isLoading,
        onReload = onRefresh
    ) {
        SummaryCard(state = state)

        if (state.isOffline) {
            SectionCard {
                NoticeCard(
                    symbol = Icons.Rounded.Info,
                    title = "Offline",
                    message = "Showing the last data saved on this phone. Tap refresh to try the server again.",
                    tint = palette.orange
                )
            }
        }

        if (state.children.isEmpty()) {
            if (state.isLoading) {
                SectionCard {
                    NoticeCard(
                        symbol = Icons.Rounded.PhoneAndroid,
                        title = "Loading children",
                        message = "Getting your linked child phones from the server.",
                        tint = palette.accent
                    )
                }
            } else {
                CardGroup(title = "Children") {
                    NoticeCard(
                        symbol = Icons.Rounded.Add,
                        title = if (state.token == null) "Sign in required" else "No children yet",
                        message = if (state.token == null) {
                            "Sign in or create a parent account first. Then you can add a child phone with the 8-character code from it. You can also protect this phone from the Protection tab."
                        } else {
                            "Tap Add a Child and type the 8-character code from the child phone."
                        },
                        tint = palette.accent
                    )
                    if (state.token == null) {
                        if (onConnectFamily != null) {
                            GlassButton(
                                text = "Sign In or Create Account",
                                onClick = onConnectFamily,
                                icon = Icons.Rounded.Link
                            )
                        }
                    } else {
                        GlassButton(text = "Add a Child", onClick = onAddChild, icon = Icons.Rounded.Add)
                    }
                }
            }
        } else {
            val full = state.childCount >= state.maxChildren
            CardGroup(
                title = "Children",
                footer = "Tap a child to see its state and change its settings."
            ) {
                state.children.forEachIndexed { index, child ->
                    ChildRow(child = child, hasAlert = state.hasUnseen(child)) { onOpenChild(child.childId) }
                    if (index != state.children.lastIndex) ParentDivider()
                }
                ParentDivider()
                if (full) {
                    NoticeCard(
                        symbol = Icons.Rounded.Info,
                        title = "Family is full",
                        message = "This family has ${state.childCount} of ${state.maxChildren} children. Redeem an extra-child code in Settings to add more places.",
                        tint = palette.orange
                    )
                } else if (state.token != null) {
                    GlassButton(text = "Add a Child", onClick = onAddChild, icon = Icons.Rounded.Add)
                }
            }
        }
    }
}

@Composable
private fun SummaryCard(state: ParentModel.State) {
    val healthy = state.children.count { it.status.isHealthy() }
    val alertCount = state.alerts.size
    val p = palette
    SectionCard {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            StatusBadge(
                text = if (state.children.isEmpty()) "No children" else "Family link on",
                tint = if (state.children.isEmpty()) p.orange else p.accent
            )
            Spacer(Modifier.weight(1f))
            if (state.isOffline) StatusBadge(text = "Offline", tint = p.red)
            if (state.openRequests > 0) StatusBadge(text = "${state.openRequests} site request${if (state.openRequests == 1) "" else "s"}", tint = p.orange)
            if (state.hasUnseenAlerts) StatusBadge(text = "New alerts", tint = p.red)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SummaryTile(
                symbol = Icons.Rounded.PhoneAndroid,
                title = "Children",
                value = "${state.children.size}",
                tint = p.accent,
                modifier = Modifier.weight(1f)
            )
            SummaryTile(
                symbol = Icons.Rounded.VerifiedUser,
                title = "Protected",
                value = "$healthy",
                tint = if (healthy == state.children.size && state.children.isNotEmpty()) p.accent else p.orange,
                modifier = Modifier.weight(1f)
            )
            SummaryTile(
                symbol = Icons.Rounded.Notifications,
                title = "Alerts",
                value = "$alertCount",
                tint = if (alertCount > 0) p.orange else p.body,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun SummaryTile(
    symbol: ImageVector,
    title: String,
    value: String,
    tint: Color,
    modifier: Modifier = Modifier
) {
    val p = palette
    Column(
        modifier = modifier
            .background(p.track.copy(alpha = 0.55f), RoundedCornerShape(14.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        SymbolTile(symbol, tint, size = 34.dp)
        Text(value, fontSize = 22.sp, fontWeight = FontWeight.Bold, color = p.ink)
        Text(title, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = p.body, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun ChildRow(child: ChildRecord, hasAlert: Boolean, onClick: () -> Unit) {
    val p = palette
    val tint = statusTint(child)
    Row(
        modifier = Modifier.fillMaxWidth().pressable { onClick() },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(Icons.Rounded.PhoneAndroid, tint)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    child.name,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold,
                    color = p.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (hasAlert) {
                    Box(Modifier.size(8.dp).background(p.red, RoundedCornerShape(50)))
                }
            }
            Text(child.deviceText(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(statusText(child), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = tint)
                Text("·", color = p.body, fontSize = 12.sp)
                Text(lastSeenText(child.status.lastSeen), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
            }
        }
        Icon(Icons.Rounded.Add, contentDescription = null, tint = p.body.copy(alpha = 0f), modifier = Modifier.size(1.dp))
    }
}

// MARK: - Alerts

@Composable
private fun AlertsPage(
    state: ParentModel.State,
    onRefresh: () -> Unit,
    onViewed: () -> Unit,
    onUnlink: (String) -> Unit,
    onReviewRequest: (String, String) -> Unit,
    onOpenChange: (String, String) -> Unit,
    onOpenChild: (String) -> Unit
) {
    val alerts = state.alerts
    var confirmUnlink by remember { mutableStateOf<AlertItem?>(null) }
    LaunchedEffect(alerts.size) { onViewed() }
    ParentScreen(
        symbol = Icons.Rounded.Notifications,
        title = "Alerts",
        subtitle = when (alerts.size) {
            0 -> "Nothing to report"
            1 -> "1 event"
            else -> "${alerts.size} events"
        },
        isBusy = state.isLoading,
        onReload = onRefresh
    ) {
        if (alerts.isEmpty()) {
            SectionCard {
                NoticeCard(
                    symbol = Icons.Rounded.VerifiedUser,
                    title = "No child activity yet",
                    message = "This phone notifies you when a child phone changes a setting, enters a wrong PIN, or loses protection.",
                    tint = palette.accent
                )
            }
        } else {
            if (state.hasUnseenAlerts) {
                GlassButton(
                    text = "Mark all read",
                    onClick = onViewed,
                    prominent = false,
                    icon = Icons.Rounded.CheckCircle
                )
            }
            CardGroup(
                title = "Child activity",
                footer = "Newest first. Tap a request to answer it, or any other alert to open the child page."
            ) {
                val rows = alerts.take(40)
                LazyColumn(
                    modifier = Modifier.fillMaxWidth().heightIn(max = 520.dp),
                    verticalArrangement = Arrangement.spacedBy(0.dp)
                ) {
                    itemsIndexed(rows, key = { _, item -> "${item.child.childId}-${item.event.id}" }) { index, item ->
                        val isSiteRequest = item.event.kind == "request" &&
                            item.child.requests.any { it.id == item.event.id }
                        val openRow: () -> Unit = when {
                            isSiteRequest -> { { onReviewRequest(item.child.childId, item.event.id) } }
                            item.event.kind == "request" -> { { onOpenChange(item.child.childId, item.event.id) } }
                            else -> { { onOpenChild(item.child.childId) } }
                        }
                        AlertRow(
                            child = item.child,
                            event = item.event,
                            onUnlink = if (item.event.kind == "unlink") {
                                { confirmUnlink = item }
                            } else null,
                            onOpen = openRow
                        )
                        if (index != rows.lastIndex) ParentDivider()
                    }
                }
            }
        }
    }

    val pendingUnlink = confirmUnlink
    if (pendingUnlink != null) {
        AlertDialog(
            onDismissRequest = { confirmUnlink = null },
            title = { Text("Unlink ${pendingUnlink.child.name}?") },
            text = { Text("The child phone stops syncing with this parent phone. Its filter keeps working with the settings already applied.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmUnlink = null
                    if (pendingUnlink.event.kind == "unlink") onUnlink(pendingUnlink.child.childId)
                }) { Text("Unlink", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { confirmUnlink = null }) { Text("Keep the link") }
            }
        )
    }
}

@Composable
private fun AlertRow(
    child: ChildRecord,
    event: ChildEvent,
    onUnlink: (() -> Unit)? = null,
    onOpen: (() -> Unit)? = null
) {
    val p = palette
    val tint = eventTint(event)
    Row(
        modifier = Modifier.fillMaxWidth().clickable(enabled = onOpen != null) { onOpen?.invoke() },
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top
    ) {
        SymbolTile(eventSymbol(event), tint)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(child.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = p.ink)
            Text(event.title(), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = tint)
            Text(event.detail, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.body)
            Text(timeText(event.at), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = p.body)
            if (onUnlink != null) {
                TextButton(onClick = onUnlink) {
                    Text("Unlink this phone", fontWeight = FontWeight.Bold, color = p.red)
                }
            }
        }
        when {
            event.kind == "request" || event.kind == "unlink" -> {
                val badge = when (event.decision) {
                    "allowed" -> "Accepted"
                    "denied" -> "Declined"
                    else -> "Review"
                }
                val badgeTint = when (event.decision) {
                    "allowed" -> p.accent
                    "denied" -> p.red
                    else -> p.orange
                }
                StatusBadge(text = badge, tint = badgeTint)
            }
            onOpen != null -> Icon(
                Icons.Rounded.ChevronRight,
                contentDescription = null,
                tint = p.body.copy(alpha = 0.6f),
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

private fun parentRedeemClean(raw: String): String =
    raw.uppercase(Locale.US).filter { c -> c in 'A'..'Z' || c in '0'..'9' }.take(16)

private fun parentRedeemFormat(raw: String): String =
    parentRedeemClean(raw).chunked(4).joinToString("-")

// MARK: - Settings

@Composable
private fun SettingsPage(
    model: ParentModel,
    state: ParentModel.State,
    onRefresh: () -> Unit,
    onSaveName: (String) -> Unit,
    onDisconnect: () -> Unit,
    onDismissMessage: () -> Unit,
    onDeleteFamily: () -> Unit,
    onRedeemCode: (String, (Boolean, String?) -> Unit) -> Unit,
    onOwnerLogin: (String) -> Unit,
    onOwnerLogout: () -> Unit,
    onOwnerRefresh: () -> Unit,
    onOwnerCreate: (Int, Int, String) -> Unit,
    onOwnerRevoke: (String) -> Unit,
    onOwnerExpire: () -> Unit,
    onOwnerDismissCode: () -> Unit,
    onOwnerClose: () -> Unit,
    onResetParents: ((Boolean, String?) -> Unit) -> Unit,
    onSetAlertFilters: (ParentAlertFilters) -> Unit,
    onRegisterPush: () -> Unit,
    protectPhone: Boolean = false,
    onProtectPhoneChange: ((Boolean) -> Unit)? = null,
    onConnectFamily: (() -> Unit)? = null,
    onResetPhone: (() -> Unit)? = null
) {
    val context = LocalContext.current
    var name by remember(state.parentName) { mutableStateOf(state.parentName) }
    var confirmDisconnect by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmReset by remember { mutableStateOf(false) }
    var resetPin by remember { mutableStateOf("") }
    var resetError by remember { mutableStateOf<String?>(null) }
    var resetPinLocked by remember { mutableStateOf(false) }
    var redeemCode by remember { mutableStateOf("") }
    var redeemBusy by remember { mutableStateOf(false) }
    var redeemError by remember { mutableStateOf<String?>(null) }
    var redeemMessage by remember { mutableStateOf<String?>(null) }
    var showOwner by remember { mutableStateOf(false) }
    var ownerTaps by remember { mutableStateOf(0) }
    var lastOwnerTap by remember { mutableStateOf(0L) }
    var confirmResetParents by remember { mutableStateOf(false) }
    var resetParentsBusy by remember { mutableStateOf(false) }
    var resetParentsError by remember { mutableStateOf<String?>(null) }
    var showCreateAccount by remember { mutableStateOf(false) }
    var notificationsOn by remember {
        mutableStateOf(NotificationManagerCompat.from(context).areNotificationsEnabled())
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        notificationsOn = NotificationManagerCompat.from(context).areNotificationsEnabled()
    }
    LaunchedEffect(showOwner, state.ownerToken, state.isOwner) {
        if (showOwner && (state.ownerToken != null || state.isOwner)) onOwnerRefresh()
    }
    ParentScreen(
        symbol = Icons.Rounded.Settings,
        title = "Settings",
        subtitle = if (state.token != null) "Parent phone linked" else "No parent link yet",
        isBusy = state.isLoading,
        onReload = onRefresh
    ) {
        CardGroup(
            title = "Account",
            footer = "Use the same email and password on every parent phone. Signing out unlinks your children when no other parent phone is signed in."
        ) {
            val accountEmail = state.accountEmail
            when {
                state.token != null && accountEmail != null -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        SymbolTile(Icons.Rounded.Person, palette.accent)
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                "Signed in as",
                                color = palette.ink,
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Bold
                            )
                            Text(
                                accountEmail,
                                color = palette.accent,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                    ParentDivider()
                    CardRow(
                        symbol = Icons.Rounded.ExitToApp,
                        tint = palette.red,
                        title = "Sign Out",
                        value = "Unlinks children",
                        valueTint = palette.body,
                        showsChevron = false,
                        onClick = { confirmDisconnect = true }
                    )
                }
                state.token != null -> {
                    NoticeCard(
                        symbol = Icons.Rounded.Info,
                        title = "No email account yet",
                        message = "This phone was linked before parent accounts existed. Sign in or create an account to use this family on other parent phones.",
                        tint = palette.orange
                    )
                    GlassButton(
                        text = "Sign In",
                        onClick = { if (onConnectFamily != null) onConnectFamily() },
                        icon = Icons.Rounded.Person
                    )
                    GlassButton(
                        text = "Create Account",
                        onClick = {
                            model.clearAuth()
                            showCreateAccount = true
                        },
                        prominent = false,
                        icon = Icons.Rounded.Person
                    )
                }
                else -> {
                    NoticeCard(
                        symbol = Icons.Rounded.Person,
                        title = "Not signed in",
                        message = "Sign in or create an account to see your children and add a child phone.",
                        tint = palette.accent
                    )
                    GlassButton(
                        text = "Sign In",
                        onClick = { if (onConnectFamily != null) onConnectFamily() },
                        icon = Icons.Rounded.Person
                    )
                    GlassButton(
                        text = "Create Account",
                        onClick = {
                            model.clearAuth()
                            showCreateAccount = true
                        },
                        prominent = false,
                        icon = Icons.Rounded.Person
                    )
                }
            }
        }

        if (state.token != null) {
        CardGroup(
            title = "Parent phones",
            footer = "Another parent phone joins in the same Netlock app: set it up as Parent, then sign in with the same email and password. Or invite a parent by email. Up to 5 parent phones per family."
        ) {
            if (state.accountEmail != null) {
                var inviteEmail by remember { mutableStateOf("") }
                Text(
                    "Invite a parent",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold,
                    color = palette.ink
                )
                OutlinedTextField(
                    value = inviteEmail,
                    onValueChange = { inviteEmail = it.trim().take(254) },
                    label = { Text("Parent email") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                    enabled = !state.inviteBusy,
                    modifier = Modifier.fillMaxWidth()
                )
                state.inviteError?.let { message ->
                    Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.red)
                }
                state.inviteMessage?.let { message ->
                    Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.accent)
                }
                GlassButton(
                    text = if (state.inviteBusy) "Sending…" else "Send Invite",
                    onClick = {
                        model.inviteParent(inviteEmail)
                        inviteEmail = ""
                    },
                    enabled = inviteEmail.isNotBlank() && !state.inviteBusy,
                    busy = state.inviteBusy,
                    icon = Icons.Rounded.Person
                )
                ParentDivider()
                QrCodeImage(
                    text = "https://netlock.jcalv.workers.dev/",
                    size = 150.dp,
                    contentDescription = "QR code for the Netlock parent web page",
                    modifier = Modifier.align(Alignment.CenterHorizontally)
                )
                Text(
                    "Scan to open Netlock for parents on a computer",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.body,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth()
                )
                if (state.invites.isNotEmpty()) {
                    ParentDivider()
                    Text(
                        "Pending invites",
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        color = palette.ink
                    )
                    state.invites.forEachIndexed { index, invite ->
                        if (index > 0) ParentDivider()
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(invite.email, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = palette.ink)
                                Text(
                                    "Expires ${dateTimeText(invite.expiresAt)}",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.body
                                )
                            }
                            TextButton(
                                onClick = { model.revokeInvite(invite.id) },
                                enabled = !state.inviteBusy
                            ) {
                                Text("Revoke", color = palette.red, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                }
            }
            ParentDivider()
            CardRow(
                symbol = Icons.Rounded.PhoneAndroid,
                tint = palette.red,
                title = "Reset Other Parent Links",
                valueTint = palette.red,
                showsChevron = false,
                onClick = {
                    resetParentsError = null
                    confirmResetParents = true
                }
            )
        }

        }

        if (state.token != null) {
            val full = state.childCount >= state.maxChildren
            val capacity = if (state.maxChildren > 0) {
                (state.childCount.toFloat() / state.maxChildren.toFloat()).coerceIn(0f, 1f)
            } else 0f
            CardGroup(
                title = "Extra children",
                footer = "An extra-child code adds places to this family for new children. It works once. It is not an owner password."
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            "Child places",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold,
                            color = palette.ink,
                            modifier = Modifier.weight(1f)
                        )
                        Text(
                            "${state.childCount} of ${state.maxChildren}",
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Bold,
                            color = if (full) palette.orange else palette.accent
                        )
                    }
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .height(8.dp)
                            .background(palette.track, RoundedCornerShape(50))
                    ) {
                        Box(
                            Modifier
                                .fillMaxWidth(capacity)
                                .height(8.dp)
                                .background(if (full) palette.orange else palette.accent, RoundedCornerShape(50))
                        )
                    }
                    Text(
                        "${(state.maxChildren - state.childCount).coerceAtLeast(0)} places left" +
                            if (state.extraChildren > 0) " · ${state.extraChildren} extra" else "",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.body
                    )
                }
                ParentDivider()
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(
                        "Redeem a code",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        color = palette.body
                    )
                    OutlinedTextField(
                        value = redeemCode,
                        onValueChange = {
                            redeemCode = parentRedeemFormat(it)
                            redeemError = null
                            redeemMessage = null
                        },
                        placeholder = { Text("XXXX-XXXX-XXXX-XXXX") },
                        leadingIcon = { Icon(Icons.Rounded.VpnKey, contentDescription = null) },
                        singleLine = true,
                        textStyle = androidx.compose.ui.text.TextStyle(
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            textAlign = TextAlign.Start,
                            color = palette.ink
                        ),
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
                        enabled = !redeemBusy,
                        isError = redeemError != null,
                        modifier = Modifier.fillMaxWidth()
                    )
                    GlassButton(
                        text = if (redeemBusy) "Redeeming…" else "Redeem Code",
                        onClick = {
                            if (!redeemBusy) {
                                redeemBusy = true
                                redeemError = null
                                redeemMessage = null
                                onRedeemCode(redeemCode) { ok, message ->
                                    redeemBusy = false
                                    if (ok) {
                                        redeemCode = ""
                                        redeemMessage = message
                                    } else {
                                        redeemError = message ?: "Could not redeem the extra-child code."
                                    }
                                }
                            }
                        },
                        enabled = parentRedeemClean(redeemCode).length == 16 && !redeemBusy,
                        busy = redeemBusy,
                        icon = Icons.Rounded.VpnKey
                    )
                }
                redeemError?.let { message ->
                    NoticeCard(
                        symbol = Icons.Rounded.Warning,
                        title = "Code not accepted",
                        message = message,
                        tint = palette.red
                    )
                }
                redeemMessage?.let { message ->
                    NoticeCard(
                        symbol = Icons.Rounded.CheckCircle,
                        title = "Code redeemed",
                        message = message,
                        tint = palette.accent
                    )
                }
            }
        }

        CardGroup(
            title = "This phone",
            footer = "Protection on this phone stays on this phone. The child phone shows this parent name when it is linked."
        ) {
            if (onProtectPhoneChange != null) {
                CardToggle(
                    symbol = Icons.Rounded.PhoneAndroid,
                    title = "Protect this phone too",
                    isOn = protectPhone,
                    onChange = { next -> onProtectPhoneChange(next) },
                    subtitle = if (protectPhone) "Filtering this phone is on" else "Off"
                )
                ParentDivider()
            }
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(60) },
                label = { Text("Parent phone name") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            GlassButton(
                text = "Save Name",
                onClick = { onSaveName(name) },
                prominent = false,
                enabled = name.trim().isNotEmpty() && name.trim() != state.parentName
            )
        }

        CardGroup(
            title = "Notifications",
            footer = "Android asks for permission the first time the app opens. You can change it later in the Settings app."
        ) {
            StatusRow(
                symbol = Icons.Rounded.Notifications,
                title = "App notifications",
                value = if (notificationsOn) "On" else "Off",
                isOn = notificationsOn
            )
            ParentDivider()
            StatusRow(
                symbol = Icons.Rounded.Dns,
                title = "Push registration",
                value = if (state.pushOn) "On" else "Off",
                isOn = state.pushOn
            )
            NoticeCard(
                symbol = Icons.Rounded.Notifications,
                title = "Child alerts",
                message = if (state.pushOn) {
                    "Push notifications arrive when a child phone changes a setting, asks for a site, enters a wrong PIN, or loses protection. They also work while the app is closed."
                } else {
                    "This phone sends a notification when a child phone changes a setting, enters a wrong PIN, or loses protection. Push needs a Firebase setup; until then alerts arrive on refresh."
                },
                tint = palette.accent
            )
            GlassButton(
                text = "Open Notification Settings",
                onClick = {
                    try {
                        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        context.startActivity(intent)
                    } catch (_: Exception) {
                        // Some phones do not expose this screen.
                    }
                },
                prominent = false,
                icon = Icons.Rounded.Notifications
            )
            if (state.token != null) {
                GlassButton(
                    text = if (state.pushOn) "Refresh Push Registration" else "Retry Push Registration",
                    onClick = onRegisterPush,
                    prominent = false,
                    icon = Icons.Rounded.Notifications
                )
            }
        }

        if (state.token != null) {
            val filters = state.alertFilters
            CardGroup(
                title = "Alert filters",
                footer = "Choose which child alerts notify this phone. The alert list still shows every item."
            ) {
                CardToggle(
                    symbol = Icons.Rounded.Link,
                    title = "Site and change requests",
                    isOn = filters.request,
                    onChange = { onSetAlertFilters(filters.copy(request = it)) }
                )
                ParentDivider()
                CardToggle(
                    symbol = Icons.Rounded.Settings,
                    title = "Setting changes",
                    isOn = filters.setting && filters.parent,
                    onChange = { onSetAlertFilters(filters.copy(setting = it, parent = it)) }
                )
                ParentDivider()
                CardToggle(
                    symbol = Icons.Rounded.Key,
                    title = "Wrong PIN",
                    isOn = filters.pin,
                    onChange = { onSetAlertFilters(filters.copy(pin = it)) }
                )
                ParentDivider()
                CardToggle(
                    symbol = Icons.Rounded.Warning,
                    title = "Protection trouble",
                    isOn = filters.tamper,
                    onChange = { onSetAlertFilters(filters.copy(tamper = it)) }
                )
                ParentDivider()
                CardToggle(
                    symbol = Icons.Rounded.PhoneAndroid,
                    title = "Unlink requests",
                    isOn = filters.unlink,
                    onChange = { onSetAlertFilters(filters.copy(unlink = it)) }
                )
            }
        }

        if (state.isOwner) {
            CardGroup(
                title = "Owner",
                footer = "This account is the admin email, so the owner console opens without a separate sign-in."
            ) {
                CardRow(
                    symbol = Icons.Rounded.Lock,
                    title = "Owner Console",
                    onClick = {
                        onOwnerClose()
                        showOwner = true
                    }
                )
            }
        }

        CardGroup(
            title = "Server",
            footer = "Both apps use the same public server. Each family can only read and change its own children."
        ) {
            Box(
                Modifier.fillMaxWidth().pressable {
                    val now = System.currentTimeMillis()
                    ownerTaps = if (now - lastOwnerTap > 1500) 1 else ownerTaps + 1
                    lastOwnerTap = now
                    if (ownerTaps >= 7) {
                        ownerTaps = 0
                        onOwnerClose()
                        showOwner = true
                    }
                }
            ) {
                StatusRow(
                    symbol = Icons.Rounded.Dns,
                    title = "Server",
                    value = "Connected",
                    isOn = true
                )
            }
        }

        CardGroup(title = "What the server stores") {
            Text(
                "The server stores the link between this phone and each child phone, the settings you change, a short list of child events, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens.",
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.body
            )
        }

        if (onResetPhone != null) {
            CardGroup(
                title = "Reset this phone",
                footer = "Removes all Netlock data on this phone: mode choice, family link, parent sign-in, filters, PIN and settings. Your family and children on the server are not changed. This cannot be undone."
            ) {
                CardRow(
                    symbol = Icons.Rounded.Delete,
                    tint = palette.red,
                    title = "Reset This Phone",
                    valueTint = palette.red,
                    showsChevron = false,
                    onClick = {
                        resetPin = ""
                        resetError = null
                        resetPinLocked = PinStore.isSet && PinStore.isLockedOut
                        confirmReset = true
                    }
                )
            }
        }

        if (state.token != null) {
        CardGroup(
            title = "Family data",
            footer = "Deleting removes every child, all settings and every parent phone from the server. The child phones keep filtering with their last settings."
        ) {
            CardRow(
                symbol = Icons.Rounded.Delete,
                tint = palette.red,
                title = "Delete Family Data",
                valueTint = palette.red,
                showsChevron = false,
                onClick = { confirmDelete = true }
            )
        }

        }

    }

    if (showCreateAccount) {
        CreateAccountDialog(
            model = model,
            state = state,
            onClose = { showCreateAccount = false }
        )
    }

    if (showOwner) {
        OwnerConsoleDialog(
            state = state,
            onClose = {
                if (!state.ownerBusy) {
                    showOwner = false
                    onOwnerClose()
                }
            },
            onLogin = onOwnerLogin,
            onLogout = onOwnerLogout,
            onCreate = onOwnerCreate,
            onRevoke = onOwnerRevoke,
            onExpire = onOwnerExpire,
            onDismissCode = onOwnerDismissCode
        )
    }

    if (confirmResetParents) {
        AlertDialog(
            onDismissRequest = { if (!resetParentsBusy) confirmResetParents = false },
            title = { Text("Reset other parent links?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("This removes every other parent phone from this family. This phone stays signed in and the children stay linked. Other parent phones sign in again with the email and password. This cannot be undone.")
                    resetParentsError?.let { Text(it, color = palette.red, fontSize = 13.sp) }
                }
            },
            confirmButton = {
                TextButton(
                    enabled = !resetParentsBusy,
                    onClick = {
                        resetParentsBusy = true
                        resetParentsError = null
                        onResetParents { ok, error ->
                            resetParentsBusy = false
                            if (ok) {
                                confirmResetParents = false
                            } else {
                                resetParentsError = error ?: "Could not reset the other parent links."
                            }
                        }
                    }
                ) { Text(if (resetParentsBusy) "Resetting…" else "Reset Links", color = palette.red) }
            },
            dismissButton = {
                TextButton(
                    enabled = !resetParentsBusy,
                    onClick = { confirmResetParents = false }
                ) { Text("Cancel") }
            }
        )
    }

    if (confirmReset) {
        val needsPin = PinStore.isSet
        AlertDialog(
            onDismissRequest = { confirmReset = false },
            title = { Text("Reset this phone?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("All Netlock data on this phone is removed: family link, parent sign-in, filters, PIN and settings. Your family and children on the server are not changed. This cannot be undone.")
                    if (needsPin) {
                        Text("Enter your parent PIN to reset this phone.", color = palette.body, fontSize = 13.sp)
                        OutlinedTextField(
                            value = resetPin,
                            onValueChange = {
                                resetPin = it.filter { c -> c.isDigit() }.take(PinStore.MAX_LENGTH)
                                resetError = null
                            },
                            label = { Text("Parent PIN") },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                            isError = resetError != null,
                            modifier = Modifier.fillMaxWidth()
                        )
                        resetError?.let { Text(it, color = palette.red, fontSize = 13.sp) }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (!needsPin) {
                        confirmReset = false
                        if (PinStore.isSet) PinStore.remove()
                        onResetPhone?.invoke()
                        return@TextButton
                    }
                    when {
                        PinStore.isLockedOut -> {
                            val seconds = (PinStore.remainingMillis() / 1000L).coerceAtLeast(1L)
                            resetError = "Too many wrong PINs. Try again in $seconds seconds."
                        }
                        PinStore.verify(resetPin) -> {
                            confirmReset = false
                            resetPin = ""
                            PinStore.remove()
                            onResetPhone?.invoke()
                        }
                        else -> {
                            resetError = "Wrong PIN"
                            if (PinStore.isLockedOut) {
                                val seconds = (PinStore.remainingMillis() / 1000L).coerceAtLeast(1L)
                                resetError = "Too many wrong PINs. Try again in $seconds seconds."
                            }
                        }
                    }
                }) { Text("Reset This Phone", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { confirmReset = false }) { Text("Cancel") }
            }
        )
    }

    if (confirmDisconnect) {
        AlertDialog(
            onDismissRequest = { confirmDisconnect = false },
            title = { Text("Sign out on this phone?") },
            text = { Text("This phone forgets your sign-in. If no other parent phone is signed in, your children are unlinked from this family. You must sign in again to use the app.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmDisconnect = false
                    onDismissMessage()
                    onDisconnect()
                }) { Text("Sign Out", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { confirmDisconnect = false }) { Text("Cancel") }
            }
        )
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete all family data?") },
            text = { Text("This removes every child phone, all settings and every parent phone from the server. This cannot be undone. The child phones keep filtering with the settings they already have.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    onDismissMessage()
                    onDeleteFamily()
                }) { Text("Delete", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { confirmDelete = false }) { Text("Cancel") }
            }
        )
    }
}

// MARK: - Add child

@Composable
private fun AddChildSheet(
    state: ParentModel.State,
    onCancel: () -> Unit,
    onClaim: (String, String?) -> Unit,
    onLinked: () -> Unit
) {
    val context = LocalContext.current
    var code by remember { mutableStateOf("") }
    var parentName by remember { mutableStateOf(state.parentName) }
    var selectedFrom by remember { mutableStateOf<String?>(null) }
    var scanError by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onCancel)

    val linked = state.children.isNotEmpty() && state.message == "Child phone linked"
    LaunchedEffect(state.message) {
        if (state.message == "Child phone linked") onLinked()
    }

    Dialog(
        onDismissRequest = onCancel,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        ParentDetailScreen(
            symbol = Icons.Rounded.Person,
            title = "Add a Child",
            subtitle = "Type the 8-character code from the child phone",
            isBusy = state.isSaving,
            onBack = onCancel
        ) {
                    CardGroup(title = "Code from the child phone") {
                        Text(
                            "On the child's phone, open Netlock, go to Settings, then Family link, then Link to a Parent. Type the 8-character code here.",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.body
                        )
                        OutlinedTextField(
                            value = code,
                            onValueChange = { raw ->
                                code = raw.uppercase(Locale.US)
                                    .replace(Regex("[^A-Z0-9]"), "")
                                    .take(8)
                            },
                            placeholder = { Text("ABCD2345") },
                            singleLine = true,
                            textStyle = androidx.compose.ui.text.TextStyle(
                                fontSize = 28.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                textAlign = TextAlign.Center,
                                color = palette.ink
                            ),
                            keyboardOptions = KeyboardOptions(
                                capitalization = KeyboardCapitalization.Characters,
                                keyboardType = KeyboardType.Ascii
                            ),
                            modifier = Modifier.fillMaxWidth()
                        )
                        GlassButton(
                            text = "Scan QR Code",
                            onClick = {
                                scanError = null
                                QrScanner.scan(
                                    context = context,
                                    onResult = { raw ->
                                        val scanned = QrScanner.parsePairCode(raw)
                                        if (scanned != null) {
                                            code = scanned
                                            onClaim(scanned, selectedFrom)
                                        } else {
                                            scanError = "That is not a Netlock link code. Try again or type the code."
                                        }
                                    },
                                    onError = { message -> scanError = message }
                                )
                            },
                            prominent = false,
                            enabled = !state.isSaving,
                            icon = Icons.Rounded.QrCodeScanner
                        )
                        scanError?.let { message ->
                            Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.red)
                        }
                    }

                    if (state.children.isNotEmpty()) {
                        CardGroup(
                            title = "Copy settings from",
                            footer = "When you add the new phone, the old phone is removed from the family. Its settings, backups, 7-day report and app list move to the new phone."
                        ) {
                            val options = listOf<Pair<String?, String>>(null to "Nothing") +
                                state.children.map { child -> child.childId to child.name.ifBlank { "Child phone" } }
                            options.forEach { (id, label) ->
                                val selected = selectedFrom == id
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .defaultMinSize(minHeight = 44.dp)
                                        .background(
                                            if (selected) palette.accent.copy(alpha = 0.16f) else palette.track,
                                            RoundedCornerShape(14.dp)
                                        )
                                        .clickable(enabled = !state.isSaving) { selectedFrom = id }
                                        .padding(horizontal = 14.dp, vertical = 10.dp)
                                ) {
                                    Column {
                                        Text(
                                            label,
                                            fontSize = 15.sp,
                                            fontWeight = FontWeight.Bold,
                                            color = if (selected) palette.accent else palette.ink
                                        )
                                        Text(
                                            if (id == null) "The new phone starts with its own settings" else "Copy this child's settings to the new phone",
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = palette.body
                                        )
                                    }
                                }
                            }
                        }
                    }

                    CardGroup(title = "This parent phone") {
                        OutlinedTextField(
                            value = parentName,
                            onValueChange = { parentName = it.take(60) },
                            label = { Text("Parent name") },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }

                    if (state.error != null) {
                        SectionCard {
                            Text(state.error, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.red)
                        }
                    }

                    GlassButton(
                        text = if (state.isSaving) "Adding…" else "Add Child",
                        onClick = {
                            onClaim(code, selectedFrom)
                        },
                        enabled = code.length == 8 && !state.isSaving,
                        busy = state.isSaving,
                        icon = Icons.Rounded.CheckCircle
                    )
        }
    }
}

// MARK: - Child detail

@Composable
private fun ChildDetailScreen(
    model: ParentModel,
    state: ParentModel.State,
    child: ChildRecord,
    onClose: () -> Unit
) {
    var draft by remember(child.childId) { mutableStateOf(child.settings) }
    var showApps by remember { mutableStateOf(false) }
    var appPicker by remember { mutableStateOf<AppPickerMode?>(null) }
    var section by remember(child.childId) { mutableStateOf<ChildSection?>(null) }
    var newSite by remember(child.childId) { mutableStateOf("") }
    var newAllow by remember(child.childId) { mutableStateOf("") }
    var allowDuration by remember(child.childId) { mutableStateOf(AllowDuration.ONE_DAY) }
    var nameDraft by remember(child.childId) { mutableStateOf(child.name) }
    var showUnlink by remember { mutableStateOf(false) }
    var localError by remember { mutableStateOf<String?>(null) }
    var newKeyword by remember(child.childId) { mutableStateOf("") }
    var showPinChange by remember { mutableStateOf(false) }
    var newPin by remember { mutableStateOf("") }
    var pinError by remember { mutableStateOf<String?>(null) }
    var showResetLimits by remember(child.childId) { mutableStateOf(false) }

    LaunchedEffect(child.childId) { model.markViewed(child.childId) }
    LaunchedEffect(child.events) { model.markViewed(child.childId) }
    LaunchedEffect(child.name) { nameDraft = child.name }
    // After a save finishes (or a conflict on another parent phone), show the server copy.
    LaunchedEffect(child.settings, state.isSaving) {
        if (!state.isSaving && child.settings != draft) {
            draft = child.settings
        }
    }

    fun set(change: (ChildSettings) -> ChildSettings) {
        val updated = change(draft)
        if (updated == draft) return
        localError = null
        draft = updated
        model.saveSettings(child.childId, updated)
    }

    fun stepBack(): Boolean = when {
        showApps -> { showApps = false; true }
        appPicker != null -> { appPicker = null; true }
        section != null -> { section = null; true }
        else -> false
    }

    BackHandler {
        if (!stepBack()) onClose()
    }

    Dialog(
        onDismissRequest = { if (!stepBack()) onClose() },
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        when {
            showApps -> {
                BlockedAppsScreen(
                    child = child,
                    draft = draft,
                    onBack = { showApps = false },
                    onChange = { updated ->
                        if (updated != draft) {
                            draft = updated
                            model.saveSettings(child.childId, updated)
                        }
                    }
                )
            }
            appPicker != null -> {
                val mode = appPicker
                val sortedApps = remember(child.installedApps) {
                    child.installedApps.sortedBy { AppMetadataStore.displayName(it.id, it.name).lowercase(Locale.US) }
                }
                if (mode == AppPickerMode.LIMIT) {
                    val limited = draft.appLimits.map { it.id }.toSet()
                    AppListPickerScreen(
                        title = "App limits",
                        apps = sortedApps.filter { it.id !in limited },
                        selected = emptySet(),
                        showAdd = true,
                        onToggle = { app ->
                            if (draft.appLimits.none { it.id == app.id }) {
                                set { it.copy(appLimits = it.appLimits + ParentAppLimit(app.id, 60)) }
                            }
                            appPicker = null
                        },
                        onBack = { appPicker = null }
                    )
                } else {
                    AppListPickerScreen(
                        title = "Schedule apps",
                        apps = sortedApps,
                        selected = draft.scheduleApps.toSet(),
                        showAdd = false,
                        onToggle = { app ->
                            set { current ->
                                current.copy(
                                    scheduleApps = if (current.scheduleApps.contains(app.id)) {
                                        current.scheduleApps.filterNot { it == app.id }
                                    } else {
                                        current.scheduleApps + app.id
                                    }
                                )
                            }
                        },
                        onBack = { appPicker = null }
                    )
                }
            }
            else -> {
                val currentSection = section
                if (currentSection == null) {
                    ParentDetailScreen(
                        symbol = Icons.Rounded.PhoneAndroid,
                        title = child.name,
                        subtitle = statusText(child),
                        isBusy = state.isLoading || state.isSaving,
                        onBack = onClose,
                        onReload = { model.refresh(silent = true) }
                    ) {
                        StaggeredEntrance(child.childId, 0) { statusSection(child) }
                        StaggeredEntrance(child.childId, 1) {
                            CardGroup(title = "Settings") {
                                CardRow(
                                    symbol = Icons.Rounded.Security,
                                    title = "Protection",
                                    value = if (draft.paused) "Paused" else if (draft.filterVpn) "On" else "Off",
                                    onClick = { section = ChildSection.PROTECTION }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Apps,
                                    title = "Blocked apps",
                                    value = if (draft.blockedApps.isEmpty()) "None" else "${draft.blockedApps.size}",
                                    onClick = { section = ChildSection.BLOCKED_APPS }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.HourglassEmpty,
                                    title = "App limits",
                                    value = if (draft.appLimits.isEmpty()) "None" else "${draft.appLimits.size}",
                                    onClick = { section = ChildSection.APP_LIMITS }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Bedtime,
                                    title = "Schedules",
                                    value = if (draft.scheduleOn || draft.quietOn || draft.extraSchedules.any { it.on }) "On" else "Off",
                                    onClick = { section = ChildSection.SCHEDULES }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Public,
                                    title = "Sites & words",
                                    onClick = { section = ChildSection.SITES_WORDS }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Lock,
                                    title = "Phone locks",
                                    onClick = { section = ChildSection.PHONE_LOCKS }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Key,
                                    title = "Parent PIN",
                                    value = if (child.status.pinSet) "Set" else "Not set",
                                    onClick = {
                                        newPin = ""
                                        pinError = null
                                        showPinChange = true
                                    }
                                )
                            }
                        }
                        StaggeredEntrance(child.childId, 2) {
                            CardGroup(title = "Child") {
                                CardRow(
                                    symbol = Icons.Rounded.Notifications,
                                    title = "Site requests",
                                    value = child.requests.count { it.isOpen }.let { if (it > 0) "$it open" else "None" },
                                    onClick = { section = ChildSection.REQUESTS }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.VerifiedUser,
                                    title = "Weekly report",
                                    onClick = { section = ChildSection.REPORT }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.PanTool,
                                    title = "Child activity",
                                    onClick = { section = ChildSection.ACTIVITY }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Download,
                                    title = "Settings backup",
                                    value = if (child.backups.isEmpty()) "None" else "${child.backups.size}",
                                    onClick = { section = ChildSection.BACKUPS }
                                )
                                ParentDivider()
                                CardRow(
                                    symbol = Icons.Rounded.Person,
                                    title = "This child",
                                    onClick = { section = ChildSection.THIS_CHILD }
                                )
                            }
                        }
                        val message = localError ?: state.error
                        if (message != null) {
                            StaggeredEntrance(child.childId, 3) {
                                SectionCard {
                                    Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.red)
                                }
                            }
                        }
                    }
                } else {
                    ParentDetailScreen(
                        symbol = childSectionSymbol(currentSection),
                        title = childSectionTitle(currentSection),
                        subtitle = "",
                        isBusy = state.isLoading || state.isSaving,
                        onBack = { section = null },
                        onReload = { model.refresh(silent = true) }
                    ) {
                        when (currentSection) {
                            ChildSection.PROTECTION -> protectionPage(child, draft, ::set)
                            ChildSection.BLOCKED_APPS -> {
                                blockedAppsPage(
                                    child = child,
                                    draft = draft,
                                    set = ::set,
                                    onOpenApps = { showApps = true },
                                    onError = { localError = it }
                                )
                            }
                            ChildSection.APP_LIMITS -> {
                                appLimitsPage(
                                    child = child,
                                    draft = draft,
                                    set = ::set,
                                    onResetLimits = { showResetLimits = true },
                                    onPickApps = { appPicker = AppPickerMode.LIMIT }
                                )
                            }
                            ChildSection.SCHEDULES -> {
                                schedulesPage(
                                    draft = draft,
                                    set = ::set,
                                    onPickApps = { appPicker = AppPickerMode.SCHEDULE }
                                )
                            }
                            ChildSection.SITES_WORDS -> {
                                CardGroup(title = "Sites & words") {
                                    SubHeader("Blocked sites")
                                    blockedSitesContent(
                                        child = child,
                                        draft = draft,
                                        set = ::set,
                                        newSite = newSite,
                                        onNewSite = { newSite = it },
                                        onError = { localError = it }
                                    )
                                    ParentDivider()
                                    SubHeader("Allowed sites")
                                    allowedSitesContent(
                                        draft = draft,
                                        set = ::set,
                                        newAllow = newAllow,
                                        onNewAllow = { newAllow = it },
                                        duration = allowDuration,
                                        onDuration = { allowDuration = it },
                                        onError = { localError = it }
                                    )
                                    ParentDivider()
                                    SubHeader("Blocked words")
                                    keywordsContent(
                                        draft = draft,
                                        set = ::set,
                                        newKeyword = newKeyword,
                                        onNewKeyword = { newKeyword = it },
                                        onError = { localError = it }
                                    )
                                }
                            }
                            ChildSection.PHONE_LOCKS -> phoneLocksPage(draft, ::set)
                            ChildSection.REQUESTS -> {
                                requestsSection(
                                    child = child,
                                    onAnswer = { request, allow, minutes ->
                                        model.answerRequest(child.childId, request.id, allow, minutes)
                                    },
                                    onOpen = { request ->
                                        model.reviewRequest(child.childId, request.id)
                                    }
                                )
                            }
                            ChildSection.REPORT -> weeklyReportSection(child)
                            ChildSection.ACTIVITY -> activitySection(child, onUnlink = { showUnlink = true })
                            ChildSection.BACKUPS -> {
                                settingsBackupSection(
                                    child = child,
                                    onBackup = { model.backupSettings(child.childId) },
                                    onRestore = { backupId -> model.restoreSettings(child.childId, backupId) }
                                )
                            }
                            ChildSection.THIS_CHILD -> {
                                thisChildSection(
                                    child = child,
                                    nameDraft = nameDraft,
                                    onName = { nameDraft = it.take(60) },
                                    onRename = { model.rename(child.childId, nameDraft) },
                                    onUnlink = { showUnlink = true }
                                )
                            }
                        }
                        val message = localError ?: state.error
                        if (message != null) {
                            SectionCard {
                                Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.red)
                            }
                        }
                    }
                }
            }
        }
    }

    // Opened from a site request notification: show allow or deny at once.
    val promptRequest = state.pendingRequestId?.takeIf { state.pendingChildId == child.childId }?.let { id ->
        child.requests.firstOrNull { it.id == id && it.isOpen }
    }
    if (promptRequest != null) {
        AlertDialog(
            onDismissRequest = { model.clearPendingRequest() },
            title = { Text("Allow ${promptRequest.domain}?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (promptRequest.note.isNotBlank()) {
                        Text(promptRequest.note, fontSize = 14.sp, color = palette.body)
                    }
                    AnswerChip("Allow 30 minutes", Modifier.fillMaxWidth()) {
                        model.answerRequest(child.childId, promptRequest.id, true, 30L)
                        model.clearPendingRequest()
                    }
                    AnswerChip("Allow 1 hour", Modifier.fillMaxWidth()) {
                        model.answerRequest(child.childId, promptRequest.id, true, 60L)
                        model.clearPendingRequest()
                    }
                    AnswerChip("Allow 1 day", Modifier.fillMaxWidth()) {
                        model.answerRequest(child.childId, promptRequest.id, true, 24L * 60L)
                        model.clearPendingRequest()
                    }
                    AnswerChip("Allow 1 week", Modifier.fillMaxWidth()) {
                        model.answerRequest(child.childId, promptRequest.id, true, 7L * 24L * 60L)
                        model.clearPendingRequest()
                    }
                    AnswerChip("Allow always", Modifier.fillMaxWidth()) {
                        model.answerRequest(child.childId, promptRequest.id, true, null)
                        model.clearPendingRequest()
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    model.answerRequest(child.childId, promptRequest.id, false, null)
                    model.clearPendingRequest()
                }) { Text("Deny", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { model.clearPendingRequest() }) { Text("Cancel") }
            }
        )
    }

    if (showResetLimits) {
        AlertDialog(
            onDismissRequest = { showResetLimits = false },
            title = { Text("Turn off all limits?") },
            text = { Text("This turns off the daily screen time limit, all app limits, the app schedule and Quiet hours for ${child.name}.") },
            confirmButton = {
                TextButton(onClick = {
                    showResetLimits = false
                    set {
                        it.copy(
                            dailyLimit = 0,
                            appLimits = emptyList(),
                            scheduleOn = false,
                            scheduleApps = emptyList(),
                            quietOn = false,
                            paused = false
                        )
                    }
                }) { Text("Turn off", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { showResetLimits = false }) { Text("Cancel") }
            }
        )
    }

    if (showPinChange) {
        AlertDialog(
            onDismissRequest = { showPinChange = false },
            title = { Text("Change Child PIN") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(
                        value = newPin,
                        onValueChange = { raw ->
                            newPin = raw.filter { it.isDigit() }.take(6)
                            pinError = null
                        },
                        label = { Text("New PIN") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                        isError = pinError != null,
                        modifier = Modifier.fillMaxWidth()
                    )
                    pinError?.let { Text(it, color = palette.red, fontSize = 13.sp) }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (newPin.length != 6) {
                        pinError = "Enter a 6-digit PIN."
                    } else {
                        showPinChange = false
                        model.setChildPin(child.childId, newPin)
                    }
                }) { Text("Save PIN") }
            },
            dismissButton = {
                TextButton(onClick = { showPinChange = false }) { Text("Cancel") }
            }
        )
    }

    if (showUnlink) {
        AlertDialog(
            onDismissRequest = { showUnlink = false },
            title = { Text("Unlink ${child.name}?") },
            text = { Text("The child phone stops syncing with this parent phone. Its filter keeps working with the settings already applied.") },
            confirmButton = {
                TextButton(onClick = {
                    showUnlink = false
                    model.unlink(child.childId)
                    onClose()
                }) { Text("Unlink", color = palette.red) }
            },
            dismissButton = {
                TextButton(onClick = { showUnlink = false }) { Text("Cancel") }
            }
        )
    }
}

private enum class ChildSection {
    PROTECTION, BLOCKED_APPS, APP_LIMITS, SCHEDULES, SITES_WORDS, PHONE_LOCKS, REQUESTS, REPORT, ACTIVITY, BACKUPS, THIS_CHILD
}

private enum class AppPickerMode { LIMIT, SCHEDULE }

private fun childSectionTitle(section: ChildSection): String = when (section) {
    ChildSection.PROTECTION -> "Protection"
    ChildSection.BLOCKED_APPS -> "Blocked apps"
    ChildSection.APP_LIMITS -> "App limits"
    ChildSection.SCHEDULES -> "Schedules"
    ChildSection.SITES_WORDS -> "Sites & words"
    ChildSection.PHONE_LOCKS -> "Phone locks"
    ChildSection.REQUESTS -> "Site requests"
    ChildSection.REPORT -> "Weekly report"
    ChildSection.ACTIVITY -> "Child activity"
    ChildSection.BACKUPS -> "Settings backup"
    ChildSection.THIS_CHILD -> "This child"
}

private fun childSectionSymbol(section: ChildSection): ImageVector = when (section) {
    ChildSection.PROTECTION -> Icons.Rounded.Security
    ChildSection.BLOCKED_APPS -> Icons.Rounded.Apps
    ChildSection.APP_LIMITS -> Icons.Rounded.HourglassEmpty
    ChildSection.SCHEDULES -> Icons.Rounded.Bedtime
    ChildSection.SITES_WORDS -> Icons.Rounded.Public
    ChildSection.PHONE_LOCKS -> Icons.Rounded.Lock
    ChildSection.REQUESTS -> Icons.Rounded.Notifications
    ChildSection.REPORT -> Icons.Rounded.VerifiedUser
    ChildSection.ACTIVITY -> Icons.Rounded.PanTool
    ChildSection.BACKUPS -> Icons.Rounded.Download
    ChildSection.THIS_CHILD -> Icons.Rounded.Person
}

@Composable
private fun ColumnScope.protectionPage(child: ChildRecord, draft: ChildSettings, set: ((ChildSettings) -> ChildSettings) -> Unit) {
    CardGroup(title = "Protection") {
        CardToggle(
            symbol = Icons.Rounded.VpnKey,
            title = "Filter all apps (VPN)",
            isOn = draft.filterVpn,
            onChange = { value -> set { it.copy(filterVpn = value) } }
        )
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.PanTool,
            title = "Adult content filter",
            isOn = draft.adultFilter,
            onChange = { value -> set { it.copy(adultFilter = value) } }
        )
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.Casino,
            title = "Gambling filter",
            isOn = draft.gamblingFilter,
            onChange = { value -> set { it.copy(gamblingFilter = value) } }
        )
        ParentDivider()
        if (child.platform != "android") {
            CardToggle(
                symbol = Icons.Rounded.VisibilityOff,
                title = "Safari skin filter",
                isOn = draft.skinMask,
                onChange = { value -> set { it.copy(skinMask = value) } }
            )
        } else {
            CardToggle(
                symbol = Icons.Rounded.Search,
                title = "Safe search",
                isOn = draft.safeSearch,
                onChange = { value -> set { it.copy(safeSearch = value) } }
            )
        }
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.PauseCircle,
            title = "Pause restrictions",
            isOn = draft.paused,
            tint = if (draft.paused) palette.orange else palette.accent,
            onChange = { value -> set { it.copy(paused = value) } }
        )
    }
}

@Composable
private fun ColumnScope.blockedAppsPage(
    child: ChildRecord,
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    onOpenApps: () -> Unit,
    onError: (String) -> Unit
) {
    val p = palette
    val apps = child.installedApps
    CardGroup(title = "Blocked apps") {
        blockedAppsContent(draft = draft, onSet = set, onOpen = onOpenApps, onError = onError)
        ParentDivider()
        SubHeader("App categories")
        ParentAppCategory.entries.forEachIndexed { index, category ->
            val matches = appsInCategory(apps, category)
            val newIds = matches.map { it.id }.filter { !draft.blockedApps.contains(it) }
            val allBlocked = matches.isNotEmpty() && newIds.isEmpty()
            CardRow(
                symbol = Icons.Rounded.Apps,
                title = "Block all ${category.label.lowercase(Locale.US)}",
                value = when {
                    matches.isEmpty() -> "No apps"
                    allBlocked -> "All blocked"
                    else -> "${newIds.size} apps"
                },
                valueTint = if (matches.isEmpty() || allBlocked) p.body else p.red,
                tint = if (matches.isEmpty() || allBlocked) p.body else p.red,
                showsChevron = false,
                onClick = if (matches.isEmpty()) null else {
                    {
                        if (allBlocked) {
                            val ids = matches.map { it.id }.toSet()
                            set { it.copy(blockedApps = it.blockedApps.filterNot { id -> id in ids }) }
                        } else if (draft.blockedApps.size + newIds.size > 100) {
                            onError("You can block up to 100 apps.")
                        } else {
                            set { it.copy(blockedApps = (it.blockedApps + newIds).distinct()) }
                        }
                    }
                }
            )
            if (index != ParentAppCategory.entries.lastIndex) ParentDivider()
        }
    }
}

@Composable
private fun ColumnScope.appLimitsPage(
    child: ChildRecord,
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    onResetLimits: () -> Unit,
    onPickApps: () -> Unit
) {
    val hasLimits = draft.dailyLimit > 0 || draft.appLimits.isNotEmpty() ||
        draft.scheduleOn || draft.quietOn || draft.paused
    CardGroup(title = "Time limits") {
        limitContent(draft, set)
        ParentDivider()
        SubHeader("App limits")
        appLimitsContent(child, draft, set, onPickApps)
        ParentDivider()
        GlassButton(
            text = "Turn off all limits",
            onClick = onResetLimits,
            prominent = false,
            enabled = hasLimits
        )
    }
}

@Composable
private fun ColumnScope.schedulesPage(
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    onPickApps: () -> Unit
) {
    CardGroup(title = "Schedules") {
        scheduleContent(draft, set, onPickApps)
        ParentDivider()
        quietHoursContent(draft, set)
    }
}

@Composable
private fun ColumnScope.phoneLocksPage(draft: ChildSettings, set: ((ChildSettings) -> ChildSettings) -> Unit) {
    CardGroup(title = "Phone locks") {
        CardToggle(
            symbol = Icons.Rounded.PhoneAndroid,
            title = "Keep Phone and Messages usable",
            isOn = draft.keepEssentials,
            onChange = { value -> set { it.copy(keepEssentials = value) } }
        )
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.VpnKey,
            title = "Allow other VPNs",
            isOn = draft.allowOtherVPN,
            onChange = { value -> set { it.copy(allowOtherVPN = value) } }
        )
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.Lock,
            title = "Only parent changes settings",
            isOn = draft.parentOnly,
            onChange = { value -> set { it.copy(parentOnly = value) } }
        )
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.Delete,
            title = "Prevent Netlock from being deleted",
            isOn = draft.denyRemoval,
            onChange = { value -> set { it.copy(denyRemoval = value) } }
        )
        ParentDivider()
        CardToggle(
            symbol = Icons.Rounded.Download,
            title = "Block new app installs",
            isOn = draft.denyInstalls,
            onChange = { value -> set { it.copy(denyInstalls = value) } }
        )
    }
}

@Composable
private fun AppListPickerScreen(
    title: String,
    apps: List<InstalledApp>,
    selected: Set<String>,
    showAdd: Boolean,
    onToggle: (InstalledApp) -> Unit,
    onBack: () -> Unit
) {
    val p = palette
    val context = LocalContext.current
    var query by remember(title) { mutableStateOf("") }
    val filtered = run {
        val text = query.trim()
        if (text.isEmpty()) apps else apps.filter {
            val name = AppMetadataStore.displayName(it.id, it.name)
            name.contains(text, ignoreCase = true) || it.name.contains(text, ignoreCase = true) || it.id.contains(text, ignoreCase = true)
        }
    }
    LaunchedEffect(apps.map { it.id }) {
        AppMetadataStore.prefetch(context, apps.map { it.id })
    }
    ParentBackdrop {
        Column(
            Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .imePadding()
        ) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                DetailTopBar(
                    symbol = Icons.Rounded.Apps,
                    title = title,
                    subtitle = "${apps.size} apps",
                    onBack = onBack
                )
            }
            if (apps.isNotEmpty()) {
                Column(
                    Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp)
                ) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it },
                        placeholder = { Text("Search apps") },
                        leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                        trailingIcon = {
                            if (query.isNotEmpty()) {
                                IconButton(onClick = { query = "" }) {
                                    Icon(Icons.Rounded.Close, contentDescription = "Clear search")
                                }
                            }
                        },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp)
                    )
                }
                LazyColumn(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .weight(1f)
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp),
                    verticalArrangement = Arrangement.spacedBy(0.dp)
                ) {
                    items(filtered, key = { it.id }) { app ->
                        val isOn = selected.contains(app.id)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { onToggle(app) }
                                .padding(vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            AppIcon(app.id, if (showAdd || isOn) p.accent else p.body)
                            Text(
                                rememberAppName(app.id, app.name),
                                fontSize = 16.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = p.ink,
                                modifier = Modifier.weight(1f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            if (showAdd) {
                                Icon(Icons.Rounded.Add, contentDescription = null, tint = p.accent, modifier = Modifier.size(20.dp))
                            } else {
                                Switch(
                                    checked = isOn,
                                    onCheckedChange = { onToggle(app) },
                                    colors = SwitchDefaults.colors(
                                        checkedThumbColor = Color.White,
                                        checkedTrackColor = p.accent,
                                        uncheckedThumbColor = Color.White,
                                        uncheckedTrackColor = p.track.copy(alpha = 0.25f),
                                        uncheckedBorderColor = p.hairline
                                    )
                                )
                            }
                        }
                        ParentDivider()
                    }
                }
            }
        }
    }
}

@Composable
private fun childPinSection(onOpen: () -> Unit) {
    CardGroup(title = "Parent PIN on the child phone") {
        CardRow(
            symbol = Icons.Rounded.Key,
            title = "Change Child PIN",
            showsChevron = false,
            onClick = onOpen
        )
    }
}

@Composable
private fun statusSection(child: ChildRecord) {
    val status = child.status
    CardGroup(title = "Status") {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            StatusBadge(text = statusText(child), tint = statusTint(child))
            Spacer(Modifier.weight(1f))
            Text(lastSeenText(status.lastSeen), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = palette.body)
        }
        ParentDivider()
        StatusRow(Icons.Rounded.PanTool, "Blocked today", "${status.blocked}")
        ParentDivider()
        StatusRow(Icons.Rounded.Search, "Lookups today", "${status.queries}")
        ParentDivider()
        StatusRow(
            symbol = Icons.Rounded.VerifiedUser,
            title = "Leak check",
            value = canaryText(status.canary),
            isOn = if (status.canary == "filtered") true else if (status.canary == "leaking") false else null
        )
        ParentDivider()
        StatusRow(
            symbol = Icons.Rounded.Key,
            title = "Parent PIN",
            value = if (status.pinSet) "Set" else "Not set",
            isOn = status.pinSet
        )
        ParentDivider()
        StatusRow(
            symbol = Icons.Rounded.PhoneAndroid,
            title = "Device name",
            value = child.deviceName.ifBlank { child.name },
            isOn = null
        )
        if (child.model.isNotBlank() && !child.model.equals(child.deviceName, ignoreCase = true)) {
            ParentDivider()
            StatusRow(
                symbol = Icons.Rounded.Info,
                title = "Device model",
                value = child.model,
                isOn = null
            )
        }
        if (status.appVersion.isNotBlank()) {
            ParentDivider()
            StatusRow(Icons.Rounded.Info, "App version", status.appVersion)
        }
        if (child.linkedAt > 0) {
            ParentDivider()
            StatusRow(Icons.Rounded.Link, "Linked", dateText(child.linkedAt))
        }
    }
}

@Composable
private fun weeklyReportSection(child: ChildRecord) {
    val p = palette
    CardGroup(title = "Weekly report") {
        if (child.report.isNotEmpty()) {
            val days = child.report.takeLast(7).reversed()
            days.forEachIndexed { index, day ->
                Column(verticalArrangement = Arrangement.spacedBy(2.dp), modifier = Modifier.padding(vertical = 6.dp)) {
                    Text(day.date, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.ink)
                    Text(
                        "Blocked: ${day.blocked} · Lookups: ${day.queries}" +
                            if (day.screenMinutes > 0) " · Screen time: ${day.screenMinutes} min" else "",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = p.body
                    )
                    Text(
                        "Site requests: ${day.requests} · Events: ${day.events}",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = p.body
                    )
                }
                if (index != days.lastIndex) ParentDivider()
            }
        }
    }
}

@Composable
private fun settingsBackupSection(
    child: ChildRecord,
    onBackup: () -> Unit,
    onRestore: (String) -> Unit
) {
    val p = palette
    var pendingRestore by remember(child.childId) { mutableStateOf<String?>(null) }
    CardGroup(title = "Settings backup") {
        GlassButton(
            text = "Save Backup",
            onClick = onBackup,
            prominent = false,
            icon = Icons.Rounded.Download
        )
        child.backups.forEachIndexed { index, backup ->
            ParentDivider()
            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(backup.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = p.ink)
                    Text(dateText(backup.at), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                }
                TextButton(onClick = { pendingRestore = backup.id }) { Text("Restore") }
            }
            if (pendingRestore == backup.id) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.padding(bottom = 8.dp)) {
                    Text(
                        "Restore “${backup.name}”?",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = p.body
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        TextButton(onClick = { pendingRestore = null }) { Text("Cancel") }
                        TextButton(onClick = {
                            pendingRestore = null
                            onRestore(backup.id)
                        }) { Text("Restore Backup") }
                    }
                }
            }
        }
    }
}

@Composable
private fun ColumnScope.keywordsContent(
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    newKeyword: String,
    onNewKeyword: (String) -> Unit,
    onError: (String) -> Unit
) {
    val p = palette
    fun add() {
        val word = newKeyword.trim().lowercase()
        when {
            word.length !in 3..30 || !word.all { it in 'a'..'z' || it.isDigit() || it == '-' } ->
                onError("Enter a word of 3 to 30 letters or numbers.")
            draft.keywords.contains(word) -> onError("That word is already on the list.")
            draft.keywords.size >= 50 -> onError("You can add up to 50 words.")
            else -> {
                onNewKeyword("")
                set { it.copy(keywords = it.keywords + word) }
            }
        }
    }
    if (draft.keywords.isNotEmpty()) {
        LazyColumn(
            modifier = Modifier.fillMaxWidth().heightIn(max = 300.dp),
            verticalArrangement = Arrangement.spacedBy(0.dp)
        ) {
            items(draft.keywords, key = { it }) { word ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    SymbolTile(Icons.Rounded.Edit, p.body)
                    Text(word, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = p.ink, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    IconButton(onClick = { set { it.copy(keywords = it.keywords.filterNot { w -> w == word }) } }) {
                        Icon(Icons.Rounded.Close, contentDescription = "Remove $word", tint = p.body)
                    }
                }
                ParentDivider()
            }
        }
    }
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        OutlinedTextField(
            value = newKeyword,
            onValueChange = onNewKeyword,
            placeholder = { Text("Add a word", fontSize = 14.sp) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None),
            modifier = Modifier.weight(1f)
        )
        TextButton(onClick = { add() }, enabled = newKeyword.isNotBlank()) {
            Text("Add", fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun ColumnScope.appLimitsContent(
    child: ChildRecord,
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    onPickApps: () -> Unit
) {
    val p = palette
    val context = LocalContext.current
    val apps = child.installedApps
    val limited = draft.appLimits.map { it.id }.toSet()
    val available = apps.filter { it.id !in limited }
    fun appName(id: String): String = AppMetadataStore.displayName(id, apps.firstOrNull { it.id == id }?.name ?: "")
    LaunchedEffect(apps.map { it.id }) {
        AppMetadataStore.prefetch(context, apps.map { it.id })
    }
    if (draft.appLimits.isNotEmpty()) {
        LazyColumn(
            modifier = Modifier.fillMaxWidth().heightIn(max = 300.dp),
            verticalArrangement = Arrangement.spacedBy(0.dp)
        ) {
            items(draft.appLimits, key = { it.id }) { limit ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    AppIcon(limit.id, p.body)
                    Column(Modifier.weight(1f)) {
                        Text(appName(limit.id), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = p.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text("${limit.minutes} min a day", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                    }
                    IconButton(onClick = {
                        set { current ->
                            current.copy(appLimits = current.appLimits.map {
                                if (it.id == limit.id) it.copy(minutes = (it.minutes - 15).coerceAtLeast(15)) else it
                            })
                        }
                    }) { Icon(Icons.Rounded.Remove, contentDescription = "Fewer minutes for ${appName(limit.id)}", tint = p.body) }
                    IconButton(onClick = {
                        set { current ->
                            current.copy(appLimits = current.appLimits.map {
                                if (it.id == limit.id) it.copy(minutes = (it.minutes + 15).coerceAtMost(720)) else it
                            })
                        }
                    }) { Icon(Icons.Rounded.Add, contentDescription = "More minutes for ${appName(limit.id)}", tint = p.body) }
                    IconButton(onClick = {
                        set { current -> current.copy(appLimits = current.appLimits.filterNot { it.id == limit.id }) }
                    }) { Icon(Icons.Rounded.Close, contentDescription = "Remove limit for ${appName(limit.id)}", tint = p.body) }
                }
                ParentDivider()
            }
        }
    }
    CardRow(
        symbol = Icons.Rounded.Add,
        title = "Add an app limit",
        value = "${available.size} apps",
        showsChevron = false,
        onClick = if (available.isEmpty()) null else onPickApps
    )
}

@Composable
private fun ColumnScope.scheduleContent(
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    onPickApps: () -> Unit
) {
    val p = palette
    val chosen = draft.scheduleApps.toSet()
    CardToggle(
        symbol = Icons.Rounded.Bedtime,
        title = "Block chosen apps on a schedule",
        isOn = draft.scheduleOn,
        onChange = { value -> set { it.copy(scheduleOn = value) } }
    )
    if (draft.scheduleOn) {
        ParentDivider()
        MinuteStepper("Starts", draft.scheduleStart) { value -> set { it.copy(scheduleStart = value) } }
        ParentDivider()
        MinuteStepper("Ends", draft.scheduleEnd) { value -> set { it.copy(scheduleEnd = value) } }
    }
    ParentDivider()
    CardRow(
        symbol = Icons.Rounded.Apps,
        title = "Apps in the schedule",
        value = if (chosen.isEmpty()) "None" else "${chosen.size} chosen",
        showsChevron = false,
        onClick = onPickApps
    )
    ParentDivider()
    SubHeader("Extra schedules")
    draft.extraSchedules.forEach { item ->
        ParentDivider()
        OutlinedTextField(
            value = item.label,
            onValueChange = { value ->
                set { current ->
                    current.copy(extraSchedules = current.extraSchedules.map {
                        if (it.id == item.id) it.copy(label = value.take(40)) else it
                    })
                }
            },
            label = { Text("Schedule name") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth().padding(top = 8.dp)
        )
        Row(
            modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(if (item.on) "On" else "Off", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.ink, modifier = Modifier.weight(1f))
            Switch(
                checked = item.on,
                onCheckedChange = { value ->
                    set { current ->
                        current.copy(extraSchedules = current.extraSchedules.map {
                            if (it.id == item.id) it.copy(on = value) else it
                        })
                    }
                },
                colors = SwitchDefaults.colors(
                    checkedThumbColor = Color.White,
                    checkedTrackColor = p.accent,
                    uncheckedThumbColor = Color.White,
                    uncheckedTrackColor = p.track.copy(alpha = 0.25f),
                    uncheckedBorderColor = p.hairline
                )
            )
        }
        MinuteStepper("Starts", item.start) { value ->
            set { current ->
                current.copy(extraSchedules = current.extraSchedules.map {
                    if (it.id == item.id) it.copy(start = value) else it
                })
            }
        }
        MinuteStepper("Ends", item.end) { value ->
            set { current ->
                current.copy(extraSchedules = current.extraSchedules.map {
                    if (it.id == item.id) it.copy(end = value) else it
                })
            }
        }
        TextButton(onClick = {
            set { current -> current.copy(extraSchedules = current.extraSchedules.filterNot { it.id == item.id }) }
        }) { Text("Remove Schedule", color = p.red) }
    }
    if (draft.extraSchedules.size < 5) {
        GlassButton(
            text = "Add Another Schedule",
            onClick = {
                val id = "s${System.currentTimeMillis()}"
                set { current ->
                    current.copy(extraSchedules = current.extraSchedules + ExtraSchedule(id = id, label = "Schedule ${current.extraSchedules.size + 2}", on = true, start = 15 * 60, end = 17 * 60))
                }
            },
            prominent = false,
            icon = Icons.Rounded.Add
        )
    }
}

@Composable
private fun ColumnScope.quietHoursContent(draft: ChildSettings, set: ((ChildSettings) -> ChildSettings) -> Unit) {
    CardToggle(
        symbol = Icons.Rounded.Bedtime,
        title = "Quiet hours",
        isOn = draft.quietOn,
        onChange = { value -> set { it.copy(quietOn = value) } }
    )
    if (draft.quietOn) {
        ParentDivider()
        MinuteStepper("Starts", draft.quietStart) { value -> set { it.copy(quietStart = value) } }
        ParentDivider()
        MinuteStepper("Ends", draft.quietEnd) { value -> set { it.copy(quietEnd = value) } }
    }
}

@Composable
private fun ColumnScope.limitContent(draft: ChildSettings, set: ((ChildSettings) -> ChildSettings) -> Unit) {
    CardToggle(
        symbol = Icons.Rounded.HourglassEmpty,
        title = "Daily screen time limit",
        isOn = draft.dailyLimit > 0,
        onChange = { value -> set { it.copy(dailyLimit = if (value) 120 else 0) } }
    )
    if (draft.dailyLimit > 0) {
        ParentDivider()
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            SymbolTile(Icons.Rounded.HourglassEmpty, tint = palette.body)
            Text("Minutes a day", color = palette.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            StepButton(false) { set { it.copy(dailyLimit = (it.dailyLimit - 15).coerceIn(15, 12 * 60)) } }
            Text("${draft.dailyLimit}", color = palette.ink, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            StepButton(true) { set { it.copy(dailyLimit = (it.dailyLimit + 15).coerceIn(15, 12 * 60)) } }
        }
    }
}

@Composable
private fun ColumnScope.blockedAppsContent(
    draft: ChildSettings,
    onSet: ((ChildSettings) -> ChildSettings) -> Unit,
    onOpen: () -> Unit,
    onError: (String) -> Unit
) {
    val count = draft.blockedApps.size
    val p = palette
    CardToggle(
        symbol = Icons.Rounded.Lock,
        title = "Block chosen apps",
        isOn = draft.blockedApps.isNotEmpty(),
        onChange = { value ->
            if (value) {
                if (draft.blockedApps.isEmpty()) onError("Choose an app to block first.")
            } else {
                onSet { it.copy(blockedApps = emptyList()) }
            }
        }
    )
    ParentDivider()
    CardRow(
        symbol = Icons.Rounded.Apps,
        title = "Choose apps to block",
        value = if (count == 0) "None" else "$count",
        valueTint = if (count == 0) p.body else p.red,
        tint = if (count == 0) p.body else p.red,
        onClick = onOpen
    )
}

@Composable
private fun SubHeader(text: String) {
    Text(text, color = palette.ink, fontSize = 15.sp, fontWeight = FontWeight.Bold)
}

@Composable
private fun ColumnScope.blockedSitesContent(
    child: ChildRecord,
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    newSite: String,
    onNewSite: (String) -> Unit,
    onError: (String) -> Unit
) {
    val p = palette
    fun add() {
        val domain = normalizeDomain(newSite) ?: run {
            onError("Enter a site name like example.com.")
            return
        }
        when {
            draft.sites.contains(domain) -> onError("That site is already on the blocked list.")
            draft.sites.size >= 50 -> onError("You can block up to 50 sites.")
            else -> {
                onNewSite("")
                set { it.copy(sites = it.sites + domain) }
            }
        }
    }
    if (draft.sites.isNotEmpty()) {
        LazyColumn(
            modifier = Modifier.fillMaxWidth().heightIn(max = 300.dp),
            verticalArrangement = Arrangement.spacedBy(0.dp)
        ) {
            items(draft.sites, key = { it }) { site ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    SymbolTile(Icons.Rounded.Public, p.body)
                    Text(site, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = p.ink, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    IconButton(onClick = { set { it.copy(sites = it.sites.filterNot { s -> s == site }) } }) {
                        Icon(Icons.Rounded.Close, contentDescription = "Remove $site", tint = p.body)
                    }
                }
                ParentDivider()
            }
        }
    }
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        OutlinedTextField(
            value = newSite,
            onValueChange = onNewSite,
            placeholder = { Text("Add a site, like example.com", fontSize = 14.sp) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None),
            modifier = Modifier.weight(1f)
        )
        TextButton(onClick = { add() }, enabled = newSite.isNotBlank()) {
            Text("Add", fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun ColumnScope.allowedSitesContent(
    draft: ChildSettings,
    set: ((ChildSettings) -> ChildSettings) -> Unit,
    newAllow: String,
    onNewAllow: (String) -> Unit,
    duration: AllowDuration,
    onDuration: (AllowDuration) -> Unit,
    onError: (String) -> Unit
) {
    val p = palette
    fun add() {
        val domain = normalizeDomain(newAllow) ?: run {
            onError("Enter a site name like example.com.")
            return
        }
        if (draft.allow.none { it.domain == domain } && draft.allow.size >= 50) {
            onError("You can allow up to 50 sites.")
            return
        }
        onNewAllow("")
        val until = duration.millis?.let { System.currentTimeMillis() + it }
        set { current ->
            current.copy(
                allow = current.allow.filterNot { it.domain == domain } + AllowedSite(domain, until)
            )
        }
    }
    if (draft.allow.isNotEmpty()) {
        LazyColumn(
            modifier = Modifier.fillMaxWidth().heightIn(max = 300.dp),
            verticalArrangement = Arrangement.spacedBy(0.dp)
        ) {
            items(draft.allow, key = { it.domain }) { site ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    SymbolTile(Icons.Rounded.VerifiedUser, p.accent)
                    Column(Modifier.weight(1f)) {
                        Text(site.domain, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = p.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(expiryText(site.until), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                    }
                    IconButton(onClick = { set { it.copy(allow = it.allow.filterNot { a -> a.domain == site.domain }) } }) {
                        Icon(Icons.Rounded.Close, contentDescription = "Remove ${site.domain}", tint = p.body)
                    }
                }
                ParentDivider()
            }
        }
    }
    OutlinedTextField(
        value = newAllow,
        onValueChange = onNewAllow,
        placeholder = { Text("Add a site, like example.com", fontSize = 14.sp) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None),
        modifier = Modifier.fillMaxWidth()
    )
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        AllowDuration.entries.forEach { option ->
            val selected = option == duration
            Box(
                modifier = Modifier
                    .weight(1f)
                    .defaultMinSize(minHeight = 44.dp)
                    .background(
                        if (selected) p.accent.copy(alpha = 0.16f) else p.track,
                        RoundedCornerShape(50)
                    )
                    .clickable { onDuration(option) }
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    option.label,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (selected) p.accent else p.body,
                    maxLines = 1
                )
            }
        }
    }
    GlassButton(
        text = "Allow Site",
        onClick = { add() },
        prominent = false,
        enabled = newAllow.isNotBlank()
    )
}

@Composable
private fun requestsSection(
    child: ChildRecord,
    onAnswer: (SiteRequest, Boolean, Long?) -> Unit,
    onOpen: (SiteRequest) -> Unit
) {
    val p = palette
    CardGroup(
        title = "Request history"
    ) {
        if (child.requests.isNotEmpty()) {
            val requests = child.requests
                .sortedWith(compareByDescending<SiteRequest> { it.isOpen }.thenByDescending { it.at })
                .take(20)
            LazyColumn(
                modifier = Modifier.fillMaxWidth().heightIn(max = 480.dp),
                verticalArrangement = Arrangement.spacedBy(0.dp)
            ) {
              itemsIndexed(requests, key = { _, request -> request.id }) { index, request ->
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .then(if (request.isOpen) Modifier.clickable { onOpen(request) } else Modifier),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        SymbolTile(
                            Icons.Rounded.Public,
                            if (request.isOpen) p.orange else if (request.wasAllowed) p.accent else p.red
                        )
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                request.domain,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Bold,
                                color = p.ink,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            if (request.note.isNotBlank()) {
                                Text(
                                    "“${request.note}”",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = p.body
                                )
                            }
                            Text(
                                timeText(request.at),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = p.body
                            )
                        }
                        if (request.isOpen) {
                            Icon(
                                Icons.Rounded.ChevronRight,
                                contentDescription = null,
                                tint = p.body.copy(alpha = 0.6f),
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                    if (request.isOpen) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            AnswerChip("30m", Modifier.weight(1f)) { onAnswer(request, true, 30L) }
                            AnswerChip("1 hour", Modifier.weight(1f)) { onAnswer(request, true, 60L) }
                            AnswerChip("1 day", Modifier.weight(1f)) { onAnswer(request, true, 24L * 60L) }
                            AnswerChip("1 week", Modifier.weight(1f)) { onAnswer(request, true, 7L * 24L * 60L) }
                            AnswerChip("Always", Modifier.weight(1f)) { onAnswer(request, true, null) }
                        }
                        Row(modifier = Modifier.fillMaxWidth()) {
                            AnswerChip("Deny", Modifier.weight(1f), danger = true) { onAnswer(request, false, null) }
                        }
                    } else {
                        StatusBadge(
                            text = when {
                                request.wasExpired -> "Expired"
                                request.wasAllowed -> "Allowed · ${expiryText(request.until)}"
                                else -> "Denied"
                            },
                            tint = when {
                                request.wasExpired -> p.body
                                request.wasAllowed -> p.accent
                                else -> p.red
                            }
                        )
                    }
                }
                if (index != requests.lastIndex) ParentDivider()
              }
            }
        }
    }
}

@Composable
private fun AnswerChip(
    label: String,
    modifier: Modifier = Modifier,
    danger: Boolean = false,
    onClick: () -> Unit
) {
    val p = palette
    val tint = if (danger) p.red else p.accent
    Box(
        modifier = modifier
            .defaultMinSize(minHeight = 44.dp)
            .background(tint.copy(alpha = 0.12f), RoundedCornerShape(50))
            .clickable { onClick() }
            .padding(vertical = 9.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(label, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = tint, maxLines = 1)
    }
}

@Composable
private fun activitySection(child: ChildRecord, onUnlink: () -> Unit) {
    val p = palette
    var query by remember(child.childId) { mutableStateOf("") }
    CardGroup(
        title = "Child activity"
    ) {
        if (child.events.isNotEmpty()) {
            val all = child.events.sortedByDescending { it.at }
            if (all.size > 4) {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    placeholder = { Text("Search activity", fontSize = 14.sp) },
                    leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                    trailingIcon = {
                        if (query.isNotEmpty()) {
                            IconButton(onClick = { query = "" }) {
                                Icon(Icons.Rounded.Close, contentDescription = "Clear search")
                            }
                        }
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            val text = query.trim()
            val events = (if (text.isEmpty()) all else all.filter {
                it.detail.contains(text, ignoreCase = true) ||
                    it.title().contains(text, ignoreCase = true) ||
                    it.kind.contains(text, ignoreCase = true)
            }).take(10)
            events.forEachIndexed { index, event ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.Top
                ) {
                    SymbolTile(eventSymbol(event), eventTint(event))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(event.detail.ifBlank { event.title() }, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = palette.ink)
                        Text(timeText(event.at), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = palette.body)
                        if (event.kind == "unlink") {
                            TextButton(onClick = onUnlink) {
                                Text("Unlink this phone", fontWeight = FontWeight.Bold, color = palette.red)
                            }
                        }
                    }
                }
                if (index != events.lastIndex) ParentDivider()
            }
        }
    }
}

@Composable
private fun thisChildSection(
    child: ChildRecord,
    nameDraft: String,
    onName: (String) -> Unit,
    onRename: () -> Unit,
    onUnlink: () -> Unit
) {
    val p = palette
    CardGroup(
        title = "This child"
    ) {
        OutlinedTextField(
            value = nameDraft,
            onValueChange = onName,
            label = { Text("Name") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        GlassButton(
            text = "Save Name",
            onClick = onRename,
            prominent = false,
            enabled = nameDraft.trim().isNotEmpty() && nameDraft.trim() != child.name
        )
        ParentDivider()
        CardRow(
            symbol = Icons.Rounded.PhoneAndroid,
            tint = p.red,
            title = "Unlink This Child",
            valueTint = p.red,
            showsChevron = false,
            onClick = onUnlink
        )
    }
}

// MARK: - Blocked apps picker

@Composable
private fun BlockedAppsScreen(
    child: ChildRecord,
    draft: ChildSettings,
    onBack: () -> Unit,
    onChange: (ChildSettings) -> Unit
) {
    val p = palette
    val context = LocalContext.current
    var query by remember { mutableStateOf("") }
    val apps = remember(child.installedApps) {
        child.installedApps.sortedBy { AppMetadataStore.displayName(it.id, it.name).lowercase(Locale.US) }
    }
    val filtered = run {
        val text = query.trim()
        if (text.isEmpty()) apps else apps.filter {
            val name = AppMetadataStore.displayName(it.id, it.name)
            name.contains(text, ignoreCase = true) || it.name.contains(text, ignoreCase = true) || it.id.contains(text, ignoreCase = true)
        }
    }
    val blocked = draft.blockedApps.toSet()
    LaunchedEffect(apps.map { it.id }) {
        AppMetadataStore.prefetch(context, apps.map { it.id })
    }

    fun toggle(app: InstalledApp, checked: Boolean) {
        val next = blocked.toMutableSet()
        if (checked) next.add(app.id) else next.remove(app.id)
        onChange(draft.copy(blockedApps = next.toList()))
    }

    ParentBackdrop {
        Column(
            Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .imePadding()
        ) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                DetailTopBar(
                    symbol = Icons.Rounded.Apps,
                    title = "Blocked apps",
                    subtitle = if (blocked.isEmpty()) "None selected" else "${blocked.size} selected",
                    onBack = onBack
                )
            }
            if (apps.isNotEmpty()) {
                Column(
                    Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp)
                ) {
                    if (apps.size > 8) {
                        OutlinedTextField(
                            value = query,
                            onValueChange = { query = it },
                            placeholder = { Text("Search apps") },
                            leadingIcon = { Icon(Icons.Rounded.Search, contentDescription = null) },
                            trailingIcon = {
                                if (query.isNotEmpty()) {
                                    IconButton(onClick = { query = "" }) {
                                        Icon(Icons.Rounded.Close, contentDescription = "Clear search")
                                    }
                                }
                            },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp)
                        )
                    }
                }
                LazyColumn(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .weight(1f)
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp),
                    verticalArrangement = Arrangement.spacedBy(0.dp)
                ) {
                    if (filtered.isEmpty()) {
                        item {
                            SectionCard {
                                Text(
                                    "No apps match “$query”.",
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = p.body
                                )
                            }
                        }
                    }
                    items(filtered, key = { it.id }) { app ->
                        val isBlocked = blocked.contains(app.id)
                        val name = rememberAppName(app.id, app.name)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { toggle(app, !isBlocked) }
                                .padding(vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            AppIcon(app.id, if (isBlocked) p.red else p.body)
                            Text(name, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = p.ink, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Switch(
                                checked = isBlocked,
                                onCheckedChange = { checked -> toggle(app, checked) },
                                colors = SwitchDefaults.colors(
                                    checkedThumbColor = Color.White,
                                    checkedTrackColor = p.red,
                                    uncheckedThumbColor = Color.White,
                                    uncheckedTrackColor = p.track.copy(alpha = 0.25f),
                                    uncheckedBorderColor = p.hairline
                                )
                            )
                        }
                        ParentDivider()
                    }
                }
            }
        }
    }
}

// MARK: - Helpers

private enum class AllowDuration(val label: String, val millis: Long?) {
    ONE_HOUR("1 hour", 60 * 60 * 1000L),
    ONE_DAY("1 day", 24 * 60 * 60 * 1000L),
    ONE_WEEK("1 week", 7 * 24 * 60 * 60 * 1000L),
    ALWAYS("Always", null)
}

@Composable
private fun StepButton(plus: Boolean, onClick: () -> Unit) {
    val p = palette
    Box(
        modifier = Modifier
            .size(44.dp)
            .background(p.track, RoundedCornerShape(50))
            .pressable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Icon(if (plus) Icons.Rounded.Add else Icons.Rounded.Remove, contentDescription = if (plus) "More" else "Fewer", tint = p.ink, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun MinuteStepper(label: String, minute: Int, onMinute: (Int) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Text(label, color = palette.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        StepButton(false) { onMinute((minute - 30 + 1440) % 1440) }
        Text(formatMinute(minute), color = palette.ink, fontSize = 15.sp, fontWeight = FontWeight.Bold)
        StepButton(true) { onMinute((minute + 30) % 1440) }
    }
}

private fun formatMinute(minute: Int): String {
    val m = ((minute % 1440) + 1440) % 1440
    return String.format(Locale.US, "%02d:%02d", m / 60, m % 60)
}

private fun normalizeDomain(raw: String): String? {
    var name = raw.trim().lowercase(Locale.US)
        .removePrefix("https://")
        .removePrefix("http://")
    name = name.substringBefore('/').removeSuffix(".")
    if (!name.contains(".") || name.contains(" ") || name.length > 253) return null
    return name
}

private fun expiryText(until: Long?): String {
    if (until == null || until <= 0) return "Always"
    if (until <= System.currentTimeMillis()) return "Expired"
    return "Until " + DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(until))
}

@Composable
private fun OwnerConsoleDialog(
    state: ParentModel.State,
    onClose: () -> Unit,
    onLogin: (String) -> Unit,
    onLogout: () -> Unit,
    onCreate: (Int, Int, String) -> Unit,
    onRevoke: (String) -> Unit,
    onExpire: () -> Unit,
    onDismissCode: () -> Unit
) {
    val p = palette
    val clipboard = LocalClipboardManager.current
    var ownerPassword by remember { mutableStateOf("") }
    var extraText by remember { mutableStateOf("5") }
    var daysText by remember { mutableStateOf("30") }
    var note by remember { mutableStateOf("") }
    var formError by remember { mutableStateOf<String?>(null) }
    var copied by remember { mutableStateOf(false) }
    val signedIn = state.ownerToken != null || state.isOwner
    val expiresDate = remember(state.ownerExpiresAt) {
        if (state.ownerExpiresAt > 0) dateTimeText(state.ownerExpiresAt) else ""
    }

    // Never keep the owner password when the app goes to the background.
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { ownerPassword = "" }
    LaunchedEffect(state.ownerToken, state.ownerExpiresAt) {
        if (state.isOwner) return@LaunchedEffect
        if (state.ownerToken == null) return@LaunchedEffect
        val remaining = state.ownerExpiresAt - System.currentTimeMillis()
        if (remaining > 0) delay(remaining + 50)
        onExpire()
    }
    LaunchedEffect(state.lastCreatedOwnerCode) { copied = false }

    Dialog(
        onDismissRequest = { if (!state.ownerBusy) onClose() },
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        ParentDetailScreen(
            symbol = Icons.Rounded.Lock,
            title = "Owner access",
            subtitle = if (signedIn) "Signed in" else "Restricted",
            isBusy = state.ownerBusy,
            onBack = { if (!state.ownerBusy) onClose() }
        ) {
            if (!signedIn) {
                SectionCard {
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(64.dp)
                                .background(p.accent.copy(alpha = 0.12f), RoundedCornerShape(50)),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(Icons.Rounded.Lock, contentDescription = null, tint = p.accent, modifier = Modifier.size(28.dp))
                        }
                        Text(
                            "Owner sign-in",
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                            color = p.ink
                        )
                        Text(
                            "This area is for the app owner. Sign in with the owner password to manage extra-child codes.",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.body,
                            textAlign = TextAlign.Center
                        )
                    }
                }

                SectionCard {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        SymbolTile(Icons.Rounded.Key, p.accent)
                        OutlinedTextField(
                            value = ownerPassword,
                            onValueChange = { ownerPassword = it },
                            placeholder = { Text("Owner password") },
                            singleLine = true,
                            visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            enabled = !state.ownerBusy,
                            isError = state.ownerError != null,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    state.ownerError?.let { message ->
                        Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.red)
                    }
                    GlassButton(
                        text = if (state.ownerBusy) "Signing in…" else "Sign In",
                        onClick = {
                            val password = ownerPassword
                            ownerPassword = ""
                            onLogin(password)
                        },
                        enabled = ownerPassword.isNotEmpty() && !state.ownerBusy,
                        busy = state.ownerBusy,
                        icon = Icons.Rounded.Key
                    )
                    Text(
                        "The password is sent only to the server. It is never saved on this phone. Extra-child codes do not work here.",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = p.body
                    )
                }
            } else {
                if (state.isOwner) {
                    CardGroup(
                        title = "Owner session",
                        footer = "Signed in with the admin email. No separate owner sign-in is needed."
                    ) {
                        Text(
                            "Signed in as ${state.accountEmail ?: "owner"}",
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold,
                            color = p.ink
                        )
                    }
                } else {
                    CardGroup(
                        title = "Owner session",
                        footer = "The owner password is never saved on this phone."
                    ) {
                        Text("Signed in as owner", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = p.ink)
                        Text("Session ends: $expiresDate", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                        GlassButton(
                            text = "Sign Out",
                            onClick = onLogout,
                            prominent = false,
                            enabled = !state.ownerBusy,
                            icon = Icons.Rounded.Lock
                        )
                    }
                }

                state.ownerMessage?.let { message ->
                    NoticeCard(
                        symbol = Icons.Rounded.CheckCircle,
                        title = "Owner console",
                        message = message,
                        tint = p.accent
                    )
                }
                state.ownerError?.let { message ->
                    NoticeCard(
                        symbol = Icons.Rounded.Warning,
                        title = "Owner console error",
                        message = message,
                        tint = p.red
                    )
                }

                CardGroup(
                    title = "Make an extra-child code",
                    footer = "A code gives 1 to 100 extra places. It works once and can be revoked until it is used."
                ) {
                    OutlinedTextField(
                        value = extraText,
                        onValueChange = {
                            extraText = it.filter { c -> c.isDigit() }.take(3)
                            formError = null
                        },
                        label = { Text("Extra places (1 to 100)") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        enabled = !state.ownerBusy,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = daysText,
                        onValueChange = {
                            daysText = it.filter { c -> c.isDigit() }.take(3)
                            formError = null
                        },
                        label = { Text("Days until expiry (1 to 180)") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        enabled = !state.ownerBusy,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = note,
                        onValueChange = { note = it.take(80) },
                        label = { Text("Private note") },
                        singleLine = true,
                        enabled = !state.ownerBusy,
                        modifier = Modifier.fillMaxWidth()
                    )
                    formError?.let { message ->
                        Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.red)
                    }
                    GlassButton(
                        text = if (state.ownerBusy) "Working…" else "Create Code",
                        onClick = {
                            val places = extraText.trim().toIntOrNull()
                            val days = daysText.trim().toIntOrNull()
                            when {
                                places == null || places !in 1..100 -> {
                                    formError = "Enter 1 to 100 extra places."
                                }
                                days == null || days !in 1..180 -> {
                                    formError = "Enter 1 to 180 days."
                                }
                                else -> {
                                    formError = null
                                    onCreate(places, days, note.trim().take(80))
                                    note = ""
                                }
                            }
                        },
                        enabled = !state.ownerBusy,
                        busy = state.ownerBusy,
                        icon = Icons.Rounded.Add
                    )
                }

                CardGroup(
                    title = "Extra-child codes",
                    footer = "The full code is shown only once, when it is created."
                ) {
                    if (state.ownerCodes.isEmpty() && !state.ownerBusy) {
                        Text("No codes yet.", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                    } else {
                        state.ownerCodes.forEachIndexed { index, code ->
                            if (index > 0) ParentDivider()
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Text(
                                    code.note.ifBlank { "No note" },
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = p.ink
                                )
                                Text(
                                    "${code.extraChildren} extra places · ${ownerCodeStatusLabel(code.status)}",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (code.status == "active") p.accent else p.body
                                )
                                Text(
                                    "Expires ${dateTimeText(code.expiresAt)}",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = p.body
                                )
                                val usedAt = code.redeemedAt
                                if (code.status == "used" && usedAt != null) {
                                    Text(
                                        "Redeemed ${dateTimeText(usedAt)}",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = p.body
                                    )
                                }
                                val revokedAt = code.revokedAt
                                if (code.status == "revoked" && revokedAt != null) {
                                    Text(
                                        "Revoked ${dateTimeText(revokedAt)}",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = p.body
                                    )
                                }
                                code.redeemedByFamilyId?.let { familyId ->
                                    Text(
                                        "Redeemed by family: $familyId",
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = p.body
                                    )
                                }
                                if (code.status == "active") {
                                    TextButton(
                                        onClick = { onRevoke(code.id) },
                                        enabled = !state.ownerBusy
                                    ) {
                                        Text("Revoke", color = p.red, fontWeight = FontWeight.Bold)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // The new code opens in its own dialog, so it cannot be lost above the
    // scroll position of the form that made it.
    state.lastCreatedOwnerCode?.let { code ->
        AlertDialog(
            onDismissRequest = onDismissCode,
            title = { Text("New extra-child code") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(
                        code,
                        color = p.accent,
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        textAlign = TextAlign.Center,
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(p.accent.copy(alpha = 0.12f), RoundedCornerShape(14.dp))
                            .padding(vertical = 14.dp)
                    )
                    Text(
                        "Copy this code now. It cannot be shown again after you close this window. A code never gives owner access.",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = p.body
                    )
                    if (copied) {
                        Text(
                            "Copied to the clipboard.",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.body
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        clipboard.setText(AnnotatedString(code))
                        copied = true
                    }
                ) {
                    Text(if (copied) "Copied" else "Copy Code", fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = onDismissCode) {
                    Text("Done", fontWeight = FontWeight.Bold)
                }
            }
        )
    }
}

private fun ownerCodeStatusLabel(status: String): String = when (status) {
    "active" -> "Active"
    "used" -> "Used"
    "revoked" -> "Revoked"
    "expired" -> "Expired"
    else -> status
}

private fun dateTimeText(ms: Long): String =
    DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(ms))

private fun dateText(ms: Long): String =
    DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(ms))

private fun statusText(child: ChildRecord): String = when {
    child.status.revoked -> "Protection is off"
    child.status.paused -> "Paused"
    child.status.running -> "Protected"
    else -> "Waiting for status"
}

@Composable
private fun statusTint(child: ChildRecord): Color = when {
    child.status.revoked -> palette.red
    child.status.paused -> palette.orange
    child.status.running -> palette.accent
    else -> palette.body
}

private fun ChildStatus.isHealthy(): Boolean = !revoked && !paused && running

private fun canaryText(canary: String): String = when (canary) {
    "filtered" -> "Confirmed"
    "leaking" -> "Bypassed"
    else -> "Not tested"
}

private fun ChildRecord.deviceText(): String {
    val device = deviceName.ifBlank { name }
    // Skip the model when it repeats the name, e.g. "Pixel 7a" twice.
    if (model.isNotBlank() && !model.equals(device, ignoreCase = true) && !device.contains(model, ignoreCase = true)) {
        return if (device.isBlank()) model else "$device · $model"
    }
    if (device.isNotBlank()) return device
    return when (platform.lowercase(Locale.US)) {
        "ios" -> "iPhone"
        "android" -> "Android"
        else -> "Phone"
    }
}

private fun lastSeenText(ms: Long): String {
    if (ms <= 0) return "Never"
    val diff = System.currentTimeMillis() - ms
    return when {
        diff < 60_000 -> "Just now"
        diff < 3_600_000 -> "${diff / 60_000} min ago"
        diff < 86_400_000 -> "${diff / 3_600_000} h ago"
        else -> DateFormat.getDateInstance(DateFormat.MEDIUM).format(Date(ms))
    }
}

private fun timeText(ms: Long): String {
    if (ms <= 0) return "Just now"
    val diff = System.currentTimeMillis() - ms
    return when {
        diff < 60_000 -> "Just now"
        diff < 3_600_000 -> "${diff / 60_000} min ago"
        diff < 86_400_000 -> "${diff / 3_600_000} h ago"
        else -> DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(ms))
    }
}

@Composable
private fun eventTint(event: ChildEvent): Color = when (event.kind) {
    "tamper" -> palette.red
    "pin" -> palette.orange
    "unlink" -> palette.orange
    else -> palette.accent
}

private fun eventSymbol(event: ChildEvent): ImageVector = when (event.kind) {
    "pin" -> Icons.Rounded.Key
    "setting" -> Icons.Rounded.Edit
    "tamper" -> Icons.Rounded.Warning
    "request" -> Icons.Rounded.Edit
    "unlink" -> Icons.Rounded.Link
    "parent" -> Icons.Rounded.Edit
    else -> Icons.Rounded.Notifications
}

// MARK: - Change request dialog

/** What Accept will change for a request event, when the parent app knows it. */
private fun describeChange(event: ChildEvent): String? {
    val change = event.change
    if (change != null) {
        val key = change.key.trim().lowercase()
        val value = change.value.trim().lowercase()
        val label = when (key) {
            "adultfilter" -> "Adult content filter"
            "gamblingfilter" -> "Gambling filter"
            "skinmask" -> "Skin filter"
            "filtervpn" -> "Filter VPN"
            "safesearch" -> "Safe search"
            "allowothervpn" -> "Allow other VPNs"
            "paused" -> "Pause restrictions"
            "scheduleon" -> "App schedule"
            "quieton" -> "Quiet hours"
            "dailylimit" -> "Daily screen time limit"
            "keepessentials" -> "Keep Phone and Messages usable"
            "denyremoval" -> "Block Netlock removal"
            "denyinstalls" -> "Block new app installs"
            "parentonly" -> "Parent-only settings"
            "appslocked" -> "Locked apps"
            else -> null
        }
        if (label != null) {
            val shown = when (value) {
                "true" -> "On"
                "false" -> "Off"
                else -> value
            }
            return "$label: $shown"
        }
    }
    val text = event.detail.lowercase()
    return when {
        text.contains("turn off adult content") -> "Adult content filter: Off"
        text.contains("turn off gambling") -> "Gambling filter: Off"
        text.contains("turn on gambling") -> "Gambling filter: On"
        text.contains("turn off the skin filter") -> "Skin filter: Off"
        text.contains("turn off the filter vpn") -> "Filter VPN: Off"
        text.contains("allow other vpns") -> "Allow other VPNs: change the current setting"
        text.contains("pause restrictions") -> "Pause restrictions: On"
        text.contains("turn off the schedule") -> "App schedule: Off"
        text.contains("turn off the daily limit") -> "Daily screen time limit: Off"
        text.contains("turn off quiet hours") || text.contains("turn off bedtime") -> "Quiet hours: Off"
        text.contains("allow new app installs") -> "Block new app installs: Off"
        text.contains("allow netlock to be deleted") -> "Block Netlock removal: Off"
        else -> null
    }
}

/**
 * Accept or decline a change request the child phone sent. Accept applies the
 * requested setting when the app knows it, then answers the request.
 */
@Composable
private fun ChangeRequestDialog(
    model: ParentModel,
    state: ParentModel.State,
    child: ChildRecord,
    event: ChildEvent,
    onClose: () -> Unit
) {
    val p = palette
    var busy by remember(event.id) { mutableStateOf(false) }
    val decision = event.decision
    LaunchedEffect(decision, state.error) {
        if (decision != null || state.error != null) busy = false
    }
    val changeText = describeChange(event)
    AlertDialog(
        onDismissRequest = { if (!busy) onClose() },
        title = { Text(event.title()) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(child.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = p.ink)
                Text(event.detail, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                Text(timeText(event.at), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                when (decision) {
                    "allowed" -> StatusBadge(text = "Accepted", tint = p.accent)
                    "denied" -> StatusBadge(text = "Declined", tint = p.red)
                    null -> {
                        if (busy) {
                            Text("Sending…", fontSize = 14.sp, color = p.body)
                        } else {
                            if (changeText != null) {
                                Text(
                                    "Accept will set $changeText on the child phone.",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = p.body
                                )
                            }
                            AnswerChip("Accept", Modifier.fillMaxWidth()) {
                                if (!busy) {
                                    busy = true
                                    model.answerEventRequest(child.childId, event.id, true)
                                }
                            }
                            AnswerChip("Decline", Modifier.fillMaxWidth(), danger = true) {
                                if (!busy) {
                                    busy = true
                                    model.answerEventRequest(child.childId, event.id, false)
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            if (decision != null) {
                TextButton(onClick = onClose) { Text("Close") }
            } else {
                TextButton(onClick = onClose, enabled = !busy) { Text("Cancel") }
            }
        }
    )
}

// MARK: - Site request screen

/**
 * A site request on its own screen, opened from a notification or an alert row.
 * The parent picks an allow time or denies it. The answer is sent at once, and
 * the child phone gets the new allow list on its next sync or push.
 */
@Composable
private fun RequestReviewScreen(
    model: ParentModel,
    state: ParentModel.State,
    childId: String,
    requestId: String,
    onClose: () -> Unit
) {
    val p = palette
    val child = state.children.firstOrNull { it.childId == childId }
    val request = child?.requests?.firstOrNull { it.id == requestId }
    var busy by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<String?>(null) }
    var localError by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(requestId) { model.refresh(silent = true) }
    LaunchedEffect(request?.state, busy) {
        if (busy && request != null && !request.isOpen) {
            busy = false
            result = if (request.wasAllowed) "${request.domain} is now allowed" else "${request.domain} was denied"
        }
    }
    LaunchedEffect(state.error, busy) {
        val error = state.error
        if (busy && error != null) {
            busy = false
            localError = error
            model.dismissMessage()
        }
    }
    BackHandler(onBack = onClose)

    fun answer(allow: Boolean, minutes: Long?) {
        val target = request ?: return
        if (busy) return
        busy = true
        localError = null
        model.answerRequest(childId, target.id, allow, minutes)
    }

    Dialog(
        onDismissRequest = onClose,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        ParentDetailScreen(
            symbol = Icons.Rounded.Public,
            title = "Site request",
            subtitle = child?.name ?: "Child phone",
            isBusy = state.isLoading || busy,
            onBack = onClose,
            onReload = { model.refresh(silent = true) }
        ) {
            if (request == null) {
                SectionCard {
                    NoticeCard(
                        symbol = Icons.Rounded.Public,
                        title = "Request not found",
                        message = "This request may already be answered or the child phone is no longer linked.",
                        tint = p.orange
                    )
                    GlassButton(text = "Close", onClick = onClose, prominent = false)
                }
            } else {
                SectionCard {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        SymbolTile(Icons.Rounded.Public, if (result == null) p.orange else p.accent)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(request.domain, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = p.ink)
                            Text(timeText(request.at), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.body)
                        }
                    }
                    if (request.note.isNotBlank()) {
                        Text(
                            "“${request.note}”",
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.body
                        )
                    }
                }

                val done = result
                when {
                    done != null -> SectionCard {
                        NoticeCard(
                            symbol = Icons.Rounded.CheckCircle,
                            title = done,
                            message = "The child phone gets the change on its next sync or push.",
                            tint = p.accent
                        )
                        GlassButton(text = "Done", onClick = onClose)
                    }
                    request.isOpen -> CardGroup(
                        title = "Your answer",
                        footer = "Allowing adds this site to the child's allow list for the time you pick. Denying keeps it blocked."
                    ) {
                        AnswerChip("Allow 30 minutes", Modifier.fillMaxWidth()) { answer(true, 30L) }
                        AnswerChip("Allow 1 hour", Modifier.fillMaxWidth()) { answer(true, 60L) }
                        AnswerChip("Allow 1 day", Modifier.fillMaxWidth()) { answer(true, 24L * 60L) }
                        AnswerChip("Allow 1 week", Modifier.fillMaxWidth()) { answer(true, 7L * 24L * 60L) }
                        AnswerChip("Allow always", Modifier.fillMaxWidth()) { answer(true, null) }
                        AnswerChip("Deny", Modifier.fillMaxWidth(), danger = true) { answer(false, null) }
                    }
                    else -> SectionCard {
                        StatusBadge(
                            text = when {
                                request.wasExpired -> "Expired"
                                request.wasAllowed -> "Allowed · ${expiryText(request.until)}"
                                else -> "Denied"
                            },
                            tint = when {
                                request.wasExpired -> p.body
                                request.wasAllowed -> p.accent
                                else -> p.red
                            }
                        )
                        GlassButton(text = "Done", onClick = onClose)
                    }
                }

                val message = localError ?: state.error
                if (message != null) {
                    SectionCard {
                        Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.red)
                    }
                }
            }
        }
    }
}
