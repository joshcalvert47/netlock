package com.joshc.netlock.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Block
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.rounded.Block
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.activity.compose.BackHandler
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.joshc.netlock.R
import com.joshc.netlock.data.Totp
import com.joshc.netlock.vm.MainViewModel

@Composable
fun NetlockApp(
    model: MainViewModel,
    onTurnOn: () -> Unit,
    onResume: () -> Unit,
    onSwitchMode: (() -> Unit)? = null,
    embedded: Boolean = false
) {
    val state by model.state.collectAsStateWithLifecycle()
    val settingsLocked = state.parentOnly && !state.parentOnlyUnlocked && state.onboardingDone

    NetlockTheme {
        Box(Modifier.fillMaxSize()) {
        var tab by remember { mutableStateOf(AppTab.PROTECTION) }
        var showOnboarding by remember { mutableStateOf(false) }
        var onboardingIncomplete by remember { mutableStateOf(false) }

        // System swipe back from another tab returns to the protection page.
        BackHandler(enabled = tab != AppTab.PROTECTION && !showOnboarding) {
            tab = AppTab.PROTECTION
        }

        // First launch opens the setup wizard once, until it is finished.
        LaunchedEffect(state.onboardingDone, state.parentOnly) {
            if (!state.onboardingDone && !state.parentOnly) showOnboarding = true
            if (state.parentOnly) showOnboarding = false
        }

        NetlockBackdrop {
            Column(
                Modifier
                    .fillMaxSize()
                    .then(if (embedded) Modifier else Modifier.statusBarsPadding())
                    .imePadding()
            ) {
                if (embedded) {
                    EmbeddedTabRow(current = tab, onSelect = { tab = it })
                }
                Box(Modifier.fillMaxWidth().weight(1f)) {
                    Box(
                        Modifier
                            .fillMaxSize()
                            .alpha(if (settingsLocked && tab != AppTab.PROTECTION) 0.4f else 1f)
                    ) {
                    when (tab) {
                        AppTab.PROTECTION -> ProtectionScreen(
                            state = state,
                            onRefresh = model::refresh,
                            onOpenTab = { tab = it },
                            onOpenSettings = { tab = AppTab.SETTINGS },
                            onOpenSetup = {
                                onboardingIncomplete = true
                                showOnboarding = true
                            },
                            onTurnOn = onTurnOn,
                            onResume = onResume
                        )

                        AppTab.BLOCKERS -> BlockersScreen(
                            state = state,
                            onRefresh = model::refresh,
                            onOpenTab = { tab = it },
                            onEnableAdmin = model::openAdminSetup,
                            onEnableAppLock = model::openAppLockSetup,
                            onDisableAdmin = model::requestAdminOff,
                            onDisableAppLock = model::requestDisableAppLock,
                            onAppsLock = model::requestAppsLock,
                            onToggleApp = model::toggleLockedApp,
                            onAlwaysOn = model::setAlwaysOn,
                            onLockNow = model::lockNow,
                            onAdultFilter = model::setAdultFilter,
                            onSafeSearch = model::setSafeSearch,
                            onOpenUsageAccess = model::openUsageAccess,
                            onSetAppLimit = model::setAppLimit,
                            onSetScheduleEnabled = model::setAppScheduleEnabled,
                            onSetScheduleTime = model::setScheduleTime,
                            onSetScheduleApps = model::setScheduleApps
                        )

                        AppTab.VPN -> VpnScreen(
                            state = state,
                            onRefresh = model::refresh,
                            onToggleFilter = { want ->
                                if (want) {
                                    if (state.paused) onResume() else onTurnOn()
                                } else {
                                    model.requestStop()
                                }
                            },
                            onResume = onResume,
                            onPause = model::requestPause,
                            onRemove = model::requestStop,
                            onCheck = model::runCanary,
                            onClearLog = model::clearLog,
                            onAllowOtherVPN = model::setAllowOtherVPN
                        )

                        AppTab.SETTINGS -> SettingsScreen(
                            state = state,
                            onRefresh = model::refresh,
                            onChangePin = model::changePin,
                            onRemovePin = model::removePin,
                            onSetPin = model::setPin,
                            onRecoverySetup = model::enableRecovery,
                            onRecoveryShow = model::showRecovery,
                            onRecoveryRemove = model::removeRecovery,
                            onAddSite = model::addSite,
                            onRemoveSite = model::requestRemoveSite,
                            onAddKeyword = model::addKeyword,
                            onRemoveKeyword = model::requestRemoveKeyword,
                            onOpenFamilyLink = model::openFamilyLink,
                            onRunSetup = {
                                onboardingIncomplete = false
                                showOnboarding = true
                            },
                            onSwitchMode = onSwitchMode
                        )
                    }
                    }
                    if (settingsLocked && tab != AppTab.PROTECTION) {
                        // A parent phone locked this phone: controls stay
                        // visible but greyed out. A tap asks the parent or
                        // lets someone use the PIN. The protection page stays
                        // free to view.
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null
                                ) { model.openSettingsLock() },
                            contentAlignment = Alignment.TopCenter
                        ) {
                            Text(
                                stringResource(R.string.parent_only_notice),
                                color = palette.ink,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                textAlign = TextAlign.Center,
                                modifier = Modifier
                                    .padding(top = 16.dp, start = 24.dp, end = 24.dp)
                                    .background(palette.card, RoundedCornerShape(14.dp))
                                    .padding(horizontal = 14.dp, vertical = 10.dp)
                            )
                        }
                    }
                }
                if (!embedded) {
                    TabBar(current = tab, onSelect = { tab = it })
                }
            }

            if (showOnboarding && !settingsLocked) {
                OnboardingScreen(
                    state = state,
                    startAtFirstIncomplete = onboardingIncomplete,
                    onTurnOn = onTurnOn,
                    onSetPin = model::setPin,
                    onToggleApp = model::toggleLockedApp,
                    onEnableAdmin = model::openAdminSetup,
                    onEnableAppLock = model::openAppLockSetup,
                    onOpenUsageAccess = model::openUsageAccess,
                    onOpenFamilyLink = model::openFamilyLink,
                    onToggleSchedule = model::setAppScheduleEnabled,
                    onRefresh = model::refresh,
                    onComplete = {
                        model.completeOnboarding()
                        showOnboarding = false
                        onboardingIncomplete = false
                    }
                )
            }

        }

        if (state.appLockDialog && !settingsLocked) {
            AlertDialog(
                onDismissRequest = model::dismissAppLockDialog,
                confirmButton = {
                    TextButton(onClick = model::openAppLockFromDialog) {
                        Text(stringResource(R.string.app_lock_lost_turn_on))
                    }
                },
                dismissButton = {
                    TextButton(onClick = model::dismissAppLockDialog) {
                        Text(stringResource(R.string.app_lock_lost_later))
                    }
                },
                title = { Text(stringResource(R.string.app_lock_lost_title)) },
                text = { Text(stringResource(R.string.app_lock_lost_message)) }
            )
        }

        state.message?.let { message ->
            AlertDialog(
                onDismissRequest = model::dismissMessage,
                confirmButton = {
                    TextButton(onClick = model::dismissMessage) {
                        Text(stringResource(R.string.ok))
                    }
                },
                title = { Text(stringResource(R.string.app_name)) },
                text = { Text(message) }
            )
        }

        if (state.lockChoice) {
            AlertDialog(
                onDismissRequest = model::dismissLockChoice,
                title = { Text(stringResource(R.string.parent_only_title)) },
                text = {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            stringResource(R.string.parent_only_notice),
                            color = palette.body,
                            fontSize = 14.sp
                        )
                        if (state.pinSet) {
                            TextButton(onClick = model::usePinForSettingsLock) {
                                Text(stringResource(R.string.use_pin))
                            }
                        }
                        if (state.family.linked) {
                            TextButton(onClick = model::askParentForSettingsLock) {
                                Text(stringResource(R.string.ask_parent))
                            }
                        }
                    }
                },
                confirmButton = {
                    TextButton(onClick = model::dismissLockChoice) {
                        Text(stringResource(R.string.cancel))
                    }
                }
            )
        }

        if (state.showFamilyLink) {
            FamilyLinkSheet(
                family = state.family,
                blockedSites = state.sites,
                onDismiss = model::closeFamilyLink,
                onGetCode = model::beginFamilyPairing,
                onCancelPairing = model::cancelFamilyPairing,
                onSyncNow = model::syncFamilyNow,
                onRequestSite = model::requestSite,
                onUnlink = model::requestUnlinkFamily
            )
        }

        state.pinDialog?.let { dialog ->
            PinDialogScreen(
                dialog = dialog,
                canRecover = state.pinSet && state.recoverySet,
                canAskParent = state.family.linked,
                onDismiss = model::dismissPin,
                onSubmit = model::submitPin,
                onSubmitRecovery = model::submitRecovery,
                onStartRecovery = model::startRecovery,
                onAskParent = model::askParentFromPin
            )
        }

        state.recoverySecret?.let { secret ->
            RecoveryDialog(secret = secret, onClose = model::hideRecovery)
        }
        }
    }
}

// MARK: - Tab bar

private data class TabItem(
    val tab: AppTab,
    val title: Int,
    val filled: ImageVector,
    val outline: ImageVector
)

private val tabs = listOf(
    TabItem(AppTab.PROTECTION, R.string.tab_protection, Icons.Rounded.Shield, Icons.Outlined.Shield),
    TabItem(AppTab.VPN, R.string.tab_vpn, Icons.Rounded.Lock, Icons.Outlined.Lock),
    TabItem(AppTab.BLOCKERS, R.string.tab_blockers, Icons.Rounded.Block, Icons.Outlined.Block),
    TabItem(AppTab.SETTINGS, R.string.tab_settings, Icons.Rounded.Settings, Icons.Outlined.Settings)
)

@Composable
private fun EmbeddedTabRow(current: AppTab, onSelect: (AppTab) -> Unit) {
    val p = palette
    Column(Modifier.fillMaxWidth().background(p.background)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 8.dp)
                .background(p.card, RoundedCornerShape(14.dp))
                .padding(4.dp)
        ) {
            tabs.forEach { item ->
                val selected = item.tab == current
                val tint by animateColorAsState(
                    targetValue = if (selected) p.accent else p.body,
                    animationSpec = tween(durationMillis = 200, easing = FastOutSlowInEasing),
                    label = "tabTint"
                )
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .background(
                            if (selected) p.track else androidx.compose.ui.graphics.Color.Transparent,
                            RoundedCornerShape(10.dp)
                        )
                        .pressable { if (!selected) onSelect(item.tab) }
                        .padding(vertical = 9.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = if (selected) item.filled else item.outline,
                        contentDescription = null,
                        tint = tint,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        stringResource(item.title),
                        color = tint,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1
                    )
                }
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(p.cardLine))
    }
}

@Composable
private fun TabBar(current: AppTab, onSelect: (AppTab) -> Unit) {
    val p = palette
    val haptics = rememberHaptics()
    Column(Modifier.fillMaxWidth().background(p.card).navigationBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(p.cardLine))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp)
                .padding(top = 8.dp, bottom = 8.dp)
        ) {
            tabs.forEach { item ->
                val selected = item.tab == current
                val tint by animateColorAsState(
                    targetValue = if (selected) p.accent else p.body,
                    animationSpec = tween(durationMillis = 200, easing = FastOutSlowInEasing),
                    label = "tabTint"
                )
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .pressable {
                            if (!selected) {
                                haptics.selection()
                                onSelect(item.tab)
                            }
                        }
                        .padding(vertical = 6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    AnimatedContent(
                        targetState = selected,
                        transitionSpec = {
                            fadeIn(tween(200)) togetherWith fadeOut(tween(150))
                        },
                        label = "tabIcon"
                    ) { isSelected ->
                        Icon(
                            imageVector = if (isSelected) item.filled else item.outline,
                            contentDescription = null,
                            tint = tint,
                            modifier = Modifier.size(21.dp)
                        )
                    }
                    Text(
                        stringResource(item.title),
                        color = tint,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1
                    )
                }
            }
        }
    }
}

@Composable
private fun RecoveryDialog(secret: String, onClose: () -> Unit) {
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.recovery_dialog_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    stringResource(R.string.recovery_instructions),
                    color = palette.body,
                    fontSize = 13.sp
                )
                Text(
                    stringResource(R.string.recovery_secret_label),
                    color = palette.body,
                    fontSize = 11.sp
                )
                SelectionContainer {
                    Text(secret, fontFamily = FontFamily.Monospace, fontSize = 15.sp)
                }
                Text(
                    stringResource(R.string.recovery_uri_label),
                    color = palette.body,
                    fontSize = 11.sp
                )
                SelectionContainer {
                    Text(Totp.uri(secret), fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onClose) { Text(stringResource(R.string.close)) }
        }
    )
}
