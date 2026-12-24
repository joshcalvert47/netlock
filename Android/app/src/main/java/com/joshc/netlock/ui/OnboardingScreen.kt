package com.joshc.netlock.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.vm.MainViewModel
import kotlinx.coroutines.delay

private enum class SetupStep { WELCOME, ADULT, PERMS, APPS, SCHEDULE, PINLINK, DONE }

private val setupTasks = listOf(
    SetupStep.ADULT,
    SetupStep.PERMS,
    SetupStep.APPS,
    SetupStep.SCHEDULE,
    SetupStep.PINLINK
)

private val SetupStep.isTask: Boolean get() = this in setupTasks
private val SetupStep.taskNumber: Int? get() = setupTasks.indexOf(this).takeIf { it >= 0 }?.plus(1)

@Composable
fun OnboardingScreen(
    state: MainViewModel.UiState,
    startAtFirstIncomplete: Boolean = false,
    forOwnDevice: Boolean = false,
    onTurnOn: () -> Unit,
    onSetPin: () -> Unit,
    onToggleApp: (String) -> Unit,
    onEnableAdmin: () -> Unit,
    onEnableAppLock: () -> Unit,
    onOpenUsageAccess: () -> Unit,
    onOpenFamilyLink: () -> Unit,
    onToggleSchedule: (Boolean) -> Unit,
    onRefresh: () -> Unit,
    onComplete: () -> Unit
) {
    val p = palette
    val haptics = rememberHaptics()
    var step by remember { mutableStateOf(SetupStep.WELCOME) }
    var positioned by remember { mutableStateOf(false) }
    var firstStep by remember { mutableStateOf(true) }
    val scroll = rememberScrollState()

    LaunchedEffect(Unit) {
        if (startAtFirstIncomplete && !positioned) {
            positioned = true
            step = when {
                !state.running -> SetupStep.ADULT
                !state.pinSet -> SetupStep.PINLINK
                else -> SetupStep.DONE
            }
        }
    }

    // Move to a step: direction drives the slide, and each change gets the same
    // selection tick (plus a success tap on the last step) as iOS.
    fun go(target: SetupStep) {
        if (target == step) return
        step = target
    }

    LaunchedEffect(step) {
        scroll.animateScrollTo(0)
        if (firstStep) {
            firstStep = false
        } else {
            haptics.selection()
            if (step == SetupStep.DONE) haptics.success()
        }
    }

    // The tunnel and the system permissions change outside the app; keep
    // reading them back so a step updates by itself instead of needing another tap.
    LaunchedEffect(step) {
        if (step != SetupStep.ADULT && step != SetupStep.PERMS) return@LaunchedEffect
        repeat(20) {
            if (step == SetupStep.ADULT && state.running) return@LaunchedEffect
            delay(1_000)
            onRefresh()
        }
    }

    val canAdvance = when (step) {
        SetupStep.WELCOME -> true
        SetupStep.ADULT -> state.running
        SetupStep.PERMS -> state.owner || state.appLockService
        SetupStep.APPS -> true
        SetupStep.SCHEDULE -> true
        SetupStep.PINLINK -> state.pinSet
        SetupStep.DONE -> state.running && state.pinSet && (state.owner || state.appLockService)
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val compact = maxHeight < 480.dp
        NetlockBackdrop {
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
            // Top bar: back, step counter, empty trailing slot.
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .padding(top = 8.dp, bottom = 4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(Modifier.width(88.dp), contentAlignment = Alignment.CenterStart) {
                    if (step != SetupStep.WELCOME) {
                        Box(
                            modifier = Modifier
                                .size(32.dp)
                                .background(p.surface, CircleShape)
                                .pressable {
                                    val all = SetupStep.entries
                                    val index = all.indexOf(step)
                                    if (index > 0) go(all[index - 1])
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                Icons.Rounded.ArrowBack,
                                contentDescription = stringResource(R.string.action_back),
                                tint = p.ink,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
                Spacer(Modifier.weight(1f))
                step.taskNumber?.let { number ->
                    Text(
                        stringResource(R.string.onb_step_of, number, setupTasks.size),
                        color = p.body,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .background(p.surface, RoundedCornerShape(50))
                            .padding(horizontal = 12.dp, vertical = 5.dp)
                    )
                }
                Spacer(Modifier.weight(1f))
                Spacer(Modifier.width(88.dp))
            }

            if (step.isTask) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp)
                        .padding(bottom = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    setupTasks.forEach { task ->
                        val index = setupTasks.indexOf(task)
                        val currentIndex = setupTasks.indexOf(step)
                        val done = index < currentIndex
                        val current = task == step
                        val height by animateDpAsState(
                            targetValue = if (current) 9.dp else 5.dp,
                            animationSpec = tween(durationMillis = 400, easing = FastOutSlowInEasing),
                            label = "segmentHeight"
                        )
                        val startColor by animateColorAsState(
                            targetValue = when {
                                current -> p.accent
                                done -> p.accent.copy(alpha = 0.45f)
                                else -> p.track
                            },
                            animationSpec = tween(durationMillis = 400, easing = FastOutSlowInEasing),
                            label = "segmentStart"
                        )
                        val endColor by animateColorAsState(
                            targetValue = when {
                                current -> p.accent.copy(alpha = 0.55f)
                                done -> p.accent.copy(alpha = 0.45f)
                                else -> p.track
                            },
                            animationSpec = tween(durationMillis = 400, easing = FastOutSlowInEasing),
                            label = "segmentEnd"
                        )
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(26.dp)
                                .pressable {
                                    if (index <= setupTasks.indexOf(step)) go(task)
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Box(
                                Modifier
                                    .fillMaxWidth()
                                    .height(height)
                                    .clip(RoundedCornerShape(50))
                                    .background(Brush.horizontalGradient(listOf(startColor, endColor)))
                            ) {
                                if (current) {
                                    ShimmerOverlay(Modifier.matchParentSize())
                                }
                            }
                        }
                    }
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .verticalScroll(scroll)
                    .padding(horizontal = 20.dp)
                    .padding(
                        top = if (compact) 8.dp else if (step.isTask) 16.dp else 24.dp,
                        bottom = if (compact) 8.dp else 16.dp
                    )
            ) {
                AnimatedContent(
                    targetState = step,
                    transitionSpec = {
                        val forward = targetState.ordinal > initialState.ordinal
                        val enter = slideInHorizontally(
                            animationSpec = tween(450, easing = FastOutSlowInEasing)
                        ) { width -> if (forward) width else -width } + fadeIn(tween(450))
                        val exit = slideOutHorizontally(
                            animationSpec = tween(450, easing = FastOutSlowInEasing)
                        ) { width -> if (forward) -width else width } + fadeOut(tween(450))
                        enter togetherWith exit
                    },
                    label = "onboardingStep"
                ) { current ->
                    Column(verticalArrangement = Arrangement.spacedBy(if (compact) 14.dp else 20.dp)) {
                        OnboardingHero(current, forOwnDevice)
                        when (current) {
                            SetupStep.WELCOME -> WelcomeContent()
                            SetupStep.ADULT -> AdultContent(state, onTurnOn)
                            SetupStep.PERMS -> PermsContent(
                                state,
                                onTurnOn,
                                onEnableAdmin,
                                onEnableAppLock,
                                onOpenUsageAccess
                            )
                            SetupStep.APPS -> AppsContent(state, onToggleApp, onEnableAdmin, onEnableAppLock)
                            SetupStep.SCHEDULE -> ScheduleContent(state, onToggleSchedule)
                            SetupStep.PINLINK -> PinLinkContent(state, onSetPin, onOpenFamilyLink, forOwnDevice)
                            SetupStep.DONE -> DoneContent(state)
                        }
                    }
                }
            }

            // Footer action. The note lives in the scrolling Welcome step, so a
            // short screen or landscape never clips this bar.
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(p.card)
                    .padding(horizontal = 20.dp)
                    .padding(
                        top = if (compact) 8.dp else 12.dp,
                        bottom = if (compact) 8.dp else 14.dp
                    ),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                val primaryTitle = when {
                    !canAdvance -> when (step) {
                        SetupStep.ADULT -> stringResource(R.string.onb_blocked_vpn)
                        SetupStep.PERMS -> stringResource(R.string.onb_blocked_applock)
                        SetupStep.PINLINK -> stringResource(R.string.onb_blocked_pin)
                        SetupStep.DONE -> stringResource(R.string.onb_blocked_done)
                        else -> stringResource(R.string.onb_continue)
                    }
                    step == SetupStep.WELCOME -> stringResource(R.string.onb_start)
                    step == SetupStep.DONE -> stringResource(R.string.onb_finish)
                    else -> stringResource(R.string.onb_continue)
                }
                GlassButton(
                    text = primaryTitle,
                    onClick = {
                        if (step == SetupStep.DONE) {
                            onComplete()
                            return@GlassButton
                        }
                        val all = SetupStep.entries
                        val index = all.indexOf(step)
                        if (index + 1 < all.size) go(all[index + 1])
                    },
                    enabled = canAdvance,
                    modifier = Modifier.widthIn(max = 560.dp)
                )
            }
        }
        }
    }
}

@Composable
private fun OnboardingHero(step: SetupStep, forOwnDevice: Boolean = false) {
    val p = palette
    val title = stringResource(
        when (step) {
            SetupStep.WELCOME -> R.string.onb_welcome_title
            SetupStep.ADULT -> R.string.onb_adult_title
            SetupStep.PERMS -> R.string.onb_perms_title
            SetupStep.APPS -> R.string.onb_apps_title
            SetupStep.SCHEDULE -> R.string.onb_schedule_title
            SetupStep.PINLINK -> if (forOwnDevice) R.string.onb_pin_title else R.string.onb_pinlink_title
            SetupStep.DONE -> R.string.onb_done_title
        }
    )

    val subtitle = stringResource(
        when (step) {
            SetupStep.WELCOME -> R.string.onb_welcome_sub
            SetupStep.ADULT -> R.string.onb_adult_sub
            SetupStep.PERMS -> R.string.onb_perms_sub
            SetupStep.APPS -> R.string.onb_apps_sub
            SetupStep.SCHEDULE -> R.string.onb_schedule_sub
            SetupStep.PINLINK -> if (forOwnDevice) R.string.onb_pin_sub else R.string.onb_pinlink_sub
            SetupStep.DONE -> R.string.onb_done_sub
        }
    )
    val encouragement = stringResource(
        when (step) {
            SetupStep.WELCOME -> R.string.onb_encourage_welcome
            SetupStep.ADULT -> R.string.onb_encourage_adult
            SetupStep.PERMS -> R.string.onb_encourage_perms
            SetupStep.APPS -> R.string.onb_encourage_apps
            SetupStep.SCHEDULE -> R.string.onb_schedule_encourage
            SetupStep.PINLINK -> if (forOwnDevice) R.string.onb_encourage_pin else R.string.onb_pinlink_encourage
            SetupStep.DONE -> R.string.onb_encourage_done
        }
    )
    val badgeIcon = when (step) {
        SetupStep.WELCOME -> Icons.Rounded.Shield
        SetupStep.ADULT -> Icons.Rounded.Lock
        SetupStep.PERMS -> Icons.Rounded.Shield
        SetupStep.APPS -> Icons.Rounded.Person
        SetupStep.SCHEDULE -> Icons.Rounded.Timer
        SetupStep.PINLINK -> Icons.Rounded.Key
        SetupStep.DONE -> Icons.Rounded.CheckCircle
    }
    val shape = RoundedCornerShape(RadiusCard)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(
                Brush.linearGradient(
                    listOf(p.accent.copy(alpha = 0.20f), p.accent.copy(alpha = 0.04f))
                ),
                shape
            )
            .border(1.dp, p.accent.copy(alpha = 0.16f), shape)
            .padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Box {
                MascotFace(MascotMood.HAPPY, 72.dp)
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .size(24.dp)
                        .background(p.surface, CircleShape),
                    contentAlignment = Alignment.Center
                ) {
                    AnimatedContent(
                        targetState = badgeIcon,
                        transitionSpec = {
                            fadeIn(tween(220)) togetherWith fadeOut(tween(160))
                        },
                        label = "stepBadge"
                    ) { icon ->
                        Icon(icon, contentDescription = null, tint = p.accent, modifier = Modifier.size(13.dp))
                    }
                }
            }
            Text(
                encouragement,
                color = p.ink,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .weight(1f)
                    .background(p.surface, RoundedCornerShape(18.dp))
                    .padding(horizontal = 14.dp, vertical = 11.dp)
            )
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, color = p.ink, fontSize = 24.sp, fontWeight = FontWeight.Bold)
            Text(subtitle, color = p.body, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun LayerLine(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String) {
    val p = palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Icon(icon, contentDescription = null, tint = p.accent, modifier = Modifier.size(20.dp))
        Text(title, color = p.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun WelcomeContent() {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard {
            LayerLine(Icons.Rounded.Lock, stringResource(R.string.onb_layer_vpn))
            Hairline()
            LayerLine(Icons.Rounded.Shield, stringResource(R.string.onb_layer_keywords))
            Hairline()
            LayerLine(Icons.Rounded.Person, stringResource(R.string.onb_layer_apps))
            Hairline()
            LayerLine(Icons.Rounded.Key, stringResource(R.string.onb_layer_pin))
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Icon(Icons.Rounded.Info, contentDescription = null, tint = palette.body, modifier = Modifier.size(16.dp))
            Text(
                stringResource(R.string.onb_takes_two),
                color = palette.body,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.weight(1f)
            )
        }
        Text(
            stringResource(R.string.onb_footer_note),
            color = palette.body,
            fontSize = 13.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp)
        )
    }
}

@Composable
private fun AdultContent(state: MainViewModel.UiState, onTurnOn: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard {
            StatusRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.onb_check_vpn),
                value = when {
                    state.running -> stringResource(R.string.tunnel_connected)
                    state.paused -> stringResource(R.string.tunnel_paused)
                    else -> stringResource(R.string.tunnel_off)
                },
                isOn = state.running
            )
            StatusRow(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.onb_layer_keywords),
                value = stringResource(R.string.status_on),
                isOn = true
            )
        }
        if (state.running) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.padding(horizontal = 4.dp)
            ) {
                Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp))
                Text(
                    stringResource(R.string.onb_vpn_connected),
                    color = palette.accent,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        } else {
            GlassButton(
                text = stringResource(R.string.action_turn_on_filter),
                onClick = onTurnOn,
                icon = Icons.Rounded.Lock
            )
            Note(stringResource(R.string.onb_note_vpn))
            if (state.paused) {
                GlassButton(
                    text = stringResource(R.string.action_resume),
                    onClick = onTurnOn,
                    prominent = false,
                    icon = Icons.Rounded.Refresh
                )
            }
        }
    }
}

@Composable
private fun PermsContent(
    state: MainViewModel.UiState,
    onTurnOn: () -> Unit,
    onEnableAdmin: () -> Unit,
    onEnableAppLock: () -> Unit,
    onOpenUsageAccess: () -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard {
            StatusRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.onb_check_vpn),
                value = if (state.running) stringResource(R.string.status_on)
                else stringResource(R.string.status_off),
                isOn = state.running
            )
            if (!state.running) {
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Lock,
                    title = stringResource(R.string.action_turn_on_filter),
                    showsChevron = false,
                    onClick = onTurnOn
                )
            }
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.app_lock_service_title),
                value = if (state.appLockService) stringResource(R.string.status_on)
                else stringResource(R.string.status_off),
                isOn = state.appLockService
            )
            if (!state.appLockService) {
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Lock,
                    title = stringResource(R.string.app_lock_service_turn_on),
                    showsChevron = false,
                    onClick = onEnableAppLock
                )
            }
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Timer,
                title = stringResource(R.string.limits_usage_access),
                value = if (state.usageAccess) stringResource(R.string.status_on)
                else stringResource(R.string.status_off),
                isOn = state.usageAccess
            )
            if (!state.usageAccess) {
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Timer,
                    title = stringResource(R.string.limits_usage_grant),
                    showsChevron = false,
                    onClick = onOpenUsageAccess
                )
            }
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.admin_title),
                value = if (state.adminActive) stringResource(R.string.status_on)
                else stringResource(R.string.status_off),
                isOn = state.adminActive
            )
            if (!state.adminActive) {
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Shield,
                    title = stringResource(R.string.admin_turn_on),
                    showsChevron = false,
                    onClick = onEnableAdmin
                )
            }
        }
        if (!state.appLockService && !state.owner && AdminManager.needsRestrictedSettingsUnlock()) {
            Note(stringResource(R.string.app_lock_restricted_note))
        }
        Note(stringResource(R.string.onb_perms_note))
    }
}

@Composable
private fun AppsContent(
    state: MainViewModel.UiState,
    onToggleApp: (String) -> Unit,
    onEnableAdmin: () -> Unit,
    onEnableAppLock: () -> Unit
) {
    val p = palette
    var showPicker by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard {
            StatusRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.admin_title),
                value = if (state.adminActive) stringResource(R.string.status_on) else stringResource(R.string.status_off),
                isOn = state.adminActive
            )
            if (!state.adminActive) {
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Lock,
                    title = stringResource(R.string.admin_turn_on),
                    showsChevron = false,
                    onClick = onEnableAdmin
                )
            }
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.app_lock_service_title),
                value = if (state.appLockService) stringResource(R.string.status_on) else stringResource(R.string.status_off),
                isOn = state.appLockService
            )
            if (!state.appLockService) {
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Lock,
                    title = stringResource(R.string.app_lock_service_turn_on),
                    showsChevron = false,
                    onClick = onEnableAppLock
                )
            }
        }
        SectionCard {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    stringResource(R.string.onb_apps_value),
                    color = p.ink,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    if (state.selectedApps.isEmpty()) {
                        stringResource(R.string.apps_none_selected)
                    } else {
                        stringResource(R.string.apps_selected_count, state.selectedApps.size)
                    },
                    color = p.body,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
        GlassButton(
            text = stringResource(R.string.picker_choose),
            onClick = { showPicker = true },
            icon = Icons.Rounded.Lock,
            prominent = false
        )
        Note(stringResource(R.string.onb_note_apps))
    }

    if (showPicker) {
        AppPickerDialog(
            state = state,
            onToggleApp = onToggleApp,
            onDismiss = { showPicker = false }
        )
    }
}

@Composable
private fun ScheduleContent(state: MainViewModel.UiState, onToggleSchedule: (Boolean) -> Unit) {
    val p = palette
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    stringResource(R.string.onb_schedule_toggle),
                    color = p.ink,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.weight(1f)
                )
                Switch(
                    checked = state.appScheduleOn,
                    onCheckedChange = onToggleSchedule,
                    colors = SwitchDefaults.colors(checkedTrackColor = p.accent)
                )
            }
        }
        Note(stringResource(R.string.onb_schedule_times))
    }
}

@Composable
private fun PinLinkContent(
    state: MainViewModel.UiState,
    onSetPin: () -> Unit,
    onOpenFamilyLink: () -> Unit,
    forOwnDevice: Boolean = false
) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SectionCard {
            StatusRow(
                symbol = Icons.Rounded.Key,
                title = stringResource(R.string.onb_pin_value),
                value = if (state.pinSet) stringResource(R.string.value_set) else stringResource(R.string.value_not_set),
                isOn = state.pinSet
            )
        }
        if (!state.pinSet) {
            GlassButton(
                text = stringResource(R.string.pin_set_parent),
                onClick = onSetPin,
                icon = Icons.Rounded.Key
            )
            Note(stringResource(R.string.onb_note_pin))
        } else {
            Note(stringResource(R.string.onb_pin_set_note))
        }
        if (!forOwnDevice) {
            Hairline()
            SectionCard {
                StatusRow(
                    symbol = Icons.Rounded.Person,
                    title = stringResource(R.string.onb_link_button),
                    value = if (state.family.linked) {
                        stringResource(R.string.onb_link_linked, state.family.parentName ?: stringResource(R.string.family_linked_default))
                    } else {
                        stringResource(R.string.family_not_linked)
                    },
                    isOn = state.family.linked
                )
            }
            GlassButton(
                text = if (state.family.linked) stringResource(R.string.family_linked_to, state.family.parentName ?: stringResource(R.string.family_linked_default)) else stringResource(R.string.onb_link_button),
                onClick = onOpenFamilyLink,
                icon = Icons.Rounded.Person,
                prominent = false
            )
        }
    }
}

@Composable
private fun DoneContent(state: MainViewModel.UiState) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            CompletionBadge()
        }
        SectionCard {
            CheckLine(stringResource(R.string.onb_check_vpn), state.running)
            Hairline()
            CheckLine(stringResource(R.string.onb_check_pin), state.pinSet)
            Hairline()
            CheckLine(stringResource(R.string.onb_check_apps), state.appsLocked)
        }
        Note(stringResource(R.string.onb_note_done))
    }
}

@Composable
private fun CheckLine(title: String, passed: Boolean) {
    val p = palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(title, color = p.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        Text(
            if (passed) stringResource(R.string.onb_check_done) else stringResource(R.string.onb_check_not_yet),
            color = if (passed) p.accent else p.red,
            fontSize = 15.sp,
            fontWeight = FontWeight.Medium
        )
    }
}

@Composable
private fun Note(text: String) {
    val p = palette
    Row(
        modifier = Modifier.padding(horizontal = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Icon(Icons.Rounded.Info, contentDescription = null, tint = p.body, modifier = Modifier.size(16.dp))
        Text(text, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.Medium)
    }
}
