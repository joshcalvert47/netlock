package com.joshc.netlock.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.Casino
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Face
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Key
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.People
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.FocusMode
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Stats
import com.joshc.netlock.vm.MainViewModel
import kotlinx.coroutines.delay
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** The tabs, so a row on the dashboard can jump straight to the right screen. */
enum class AppTab { PROTECTION, VPN, BLOCKERS, SETTINGS }

/** One row in the Protection page Layers card. */
private data class LayerRowItem(
    val icon: androidx.compose.ui.graphics.vector.ImageVector,
    val title: String,
    val status: String,
    val isOn: Boolean,
    val tab: AppTab
)

// MARK: - Protection

@Composable
fun ProtectionScreen(
    state: MainViewModel.UiState,
    locked: Boolean = false,
    onRefresh: () -> Unit,
    onOpenTab: (AppTab) -> Unit,
    onOpenSetup: () -> Unit,
    onTurnOn: () -> Unit,
    onResume: () -> Unit
) {
    val p = palette
    val context = LocalContext.current
    var showReport by remember { mutableStateOf(false) }
    var usageTick by remember { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(20_000)
            usageTick = System.currentTimeMillis()
        }
    }
    val adultOn = state.adultFilter && state.running
    val keywordOn = true
    val vpnOn = state.running
    val browsersOn = state.running
    val pinOn = state.pinSet
    val layers = listOf(adultOn, keywordOn, vpnOn, browsersOn, pinOn)
    val activeLayers = layers.count { it }
    val score = activeLayers * 20

    // The same success tap as iOS when a layer comes back on.
    val haptics = rememberHaptics()
    var lastLayers by remember { mutableStateOf(activeLayers) }
    LaunchedEffect(activeLayers) {
        if (activeLayers > lastLayers) haptics.success()
        lastLayers = activeLayers
    }

    val summary = when {
        state.revoked -> stringResource(
            if (state.allowOtherVPN) R.string.summary_bypassed else R.string.summary_bypassed_off
        )
        state.paused -> stringResource(R.string.summary_paused)
        !state.running -> stringResource(R.string.summary_vpn_off)
        score >= 90 -> stringResource(R.string.summary_fully_protected)
        score >= 60 -> stringResource(R.string.summary_mostly_protected)
        score >= 25 -> stringResource(R.string.summary_partly_protected)
        score > 0 -> stringResource(R.string.summary_at_risk)
        else -> stringResource(R.string.summary_not_protected)
    }

    val vpnStatus = when {
        state.paused -> stringResource(R.string.status_paused)
        state.revoked -> stringResource(R.string.status_bypassed)
        state.running -> stringResource(R.string.status_on)
        else -> stringResource(R.string.status_off)
    }
    val lockedPackages = (state.selectedApps + state.parentBlockedApps).distinct()
    val lockedOn = state.appsLocked || state.parentBlockedApps.isNotEmpty()
    val lockedStatus = when {
        lockedOn && lockedPackages.isNotEmpty() ->
            stringResource(R.string.status_locked_count, lockedPackages.size)
        else -> stringResource(R.string.status_none)
    }

    val appLabels = remember(state.managedApps) {
        state.managedApps.associate { it.packageName to it.label }
    }
    val limitedApps = remember(state.appLimits) {
        state.appLimits.entries.sortedByDescending { it.value }
    }
    val remainingByApp = remember(state.appLimits, state.usageAccess, usageTick) {
        limitedApps.associate { entry ->
            entry.key to remainingLimitMinutes(context, entry.key, entry.value)
        }
    }
    val scheduleActive = state.appScheduleOn && state.appScheduleApps.isNotEmpty() &&
        state.appScheduleStart != state.appScheduleEnd
    val scheduleState = remember(state.appScheduleStart, state.appScheduleEnd, usageTick) {
        scheduleTimeLeft(state.appScheduleStart, state.appScheduleEnd, usageTick)
    }

    ScreenScaffold(
        symbol = Icons.Rounded.Shield,
        title = stringResource(R.string.tab_protection),
        subtitle = stringResource(R.string.layers_active, activeLayers),
        onReload = onRefresh,
        isBusy = false
    ) {
        // Score card.
        SectionCard(modifier = Modifier.cardEntrance(0)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                ScoreRing(score)
                Text(
                    summary,
                    modifier = Modifier.weight(1f),
                    color = p.ink,
                    fontSize = 17.sp,
                    lineHeight = 21.sp,
                    fontWeight = FontWeight.Bold
                )
                MascotFace(
                    mood = when {
                        score >= 100 -> MascotMood.HAPPY
                        score >= 45 -> MascotMood.CALM
                        else -> MascotMood.WORRIED
                    },
                    size = 40.dp
                )
            }

            if (!state.onboardingDone && !locked) {
                GlassButton(
                    text = stringResource(R.string.finish_setup),
                    onClick = onOpenSetup,
                    icon = Icons.Rounded.Shield
                )
            }
        }

        if (state.revoked) {
            SectionCard(modifier = Modifier.cardEntrance(1)) {
                NoticeCard(
                    symbol = Icons.Rounded.Warning,
                    title = stringResource(R.string.warn_vpn_title),
                    message = stringResource(
                        if (state.allowOtherVPN) R.string.warn_vpn_body else R.string.warn_vpn_body_off
                    )
                )
                if (!locked) {
                    Hairline()
                    GlassButton(
                        text = stringResource(R.string.action_take_back),
                        onClick = onTurnOn,
                        prominent = false
                    )
                }
            }
        } else if (state.paused) {
            SectionCard(modifier = Modifier.cardEntrance(1)) {
                NoticeCard(
                    symbol = Icons.Rounded.Pause,
                    title = stringResource(R.string.warn_paused_title),
                    message = stringResource(R.string.warn_paused_body),
                    tint = p.orange
                )
                if (!locked) {
                    Hairline()
                    GlassButton(
                        text = stringResource(R.string.action_resume),
                        onClick = onResume,
                        prominent = false
                    )
                }
            }
        }

        if (limitedApps.isNotEmpty() || scheduleActive) {
            CardGroup(
                title = stringResource(R.string.time_left_title),
                footer = stringResource(R.string.time_left_footer),
                modifier = Modifier.cardEntrance(2)
            ) {
                limitedApps.forEachIndexed { index, entry ->
                    if (index > 0) Hairline()
                    val remaining = remainingByApp[entry.key]
                    StatusRow(
                        symbol = Icons.Rounded.Timer,
                        title = appLabels[entry.key] ?: entry.key,
                        value = when {
                            !state.usageAccess || remaining == null -> stringResource(
                                R.string.limits_rule_after,
                                durationLabel(entry.value)
                            )
                            remaining <= 0 -> stringResource(R.string.limits_reached_today)
                            else -> stringResource(R.string.limits_time_left, durationLabel(remaining))
                        },
                        isOn = remaining == null || remaining > 0
                    )
                }
                if (scheduleActive) {
                    if (limitedApps.isNotEmpty()) Hairline()
                    StatusRow(
                        symbol = Icons.Rounded.CalendarMonth,
                        title = stringResource(R.string.time_left_schedule_title),
                        value = if (scheduleState.active) {
                            stringResource(R.string.time_left_schedule_now, durationLabel(scheduleState.minutes))
                        } else {
                            stringResource(
                                R.string.time_left_schedule_starts,
                                Schedule.label(state.appScheduleStart),
                                Schedule.label(state.appScheduleEnd),
                                durationLabel(scheduleState.minutes)
                            )
                        },
                        isOn = scheduleState.active
                    )
                }
            }
        }

        // Layers: the same four rows on iOS and Android.
        CardGroup(
            title = stringResource(R.string.section_layers),
            footer = stringResource(R.string.section_layers_footer),
            modifier = Modifier.cardEntrance(3)
        ) {
            val layers = listOf(
                LayerRowItem(
                    Icons.Rounded.Lock,
                    stringResource(R.string.layer_vpn),
                    vpnStatus,
                    vpnOn,
                    AppTab.VPN
                ),
                LayerRowItem(
                    Icons.Rounded.Shield,
                    stringResource(R.string.layer_adult),
                    if (adultOn) stringResource(R.string.status_filtering) else stringResource(R.string.status_off),
                    adultOn,
                    AppTab.BLOCKERS
                ),
                LayerRowItem(
                    Icons.Rounded.Lock,
                    stringResource(R.string.layer_locked),
                    lockedStatus,
                    lockedOn && lockedPackages.isNotEmpty(),
                    AppTab.BLOCKERS
                ),
                LayerRowItem(
                    Icons.Rounded.Language,
                    stringResource(R.string.layer_sites_words),
                    stringResource(R.string.status_sites_words, state.sites.size, state.keywords.size),
                    state.sites.isNotEmpty() || state.keywords.isNotEmpty(),
                    AppTab.BLOCKERS
                )
            )
            layers.forEachIndexed { index, row ->
                val tint = if (row.isOn) p.accent else p.orange
                if (index > 0) Hairline()
                CardRow(
                    symbol = row.icon,
                    title = row.title,
                    value = row.status,
                    valueTint = tint,
                    tint = tint,
                    showsChevron = !locked,
                    onClick = if (locked) null else { { onOpenTab(row.tab) } }
                )
            }
        }

        if (locked) {
            Box(Modifier.cardEntrance(4)) { ParentLockedSummary(state) }
        }

        WeeklyReportCard(
            days = state.weekly,
            lastWeek = state.lastWeekBlocked,
            queriesToday = state.queries,
            blockedToday = state.blocked,
            onOpenReport = { showReport = true },
            modifier = Modifier.cardEntrance(5)
        )

        WeekReportCard(
            days = state.weekly,
            onOpenTab = { onOpenTab(AppTab.VPN) },
            modifier = Modifier.cardEntrance(6)
        )

        FocusModeCard(modifier = Modifier.cardEntrance(7))
    }

    if (showReport) {
        ReportDialog(
            topHosts = state.topHosts,
            topApps = state.topApps,
            usageAccess = state.usageAccess,
            onDismiss = { showReport = false }
        )
    }
}

/** A 30-minute self-control timer that blocks distracting apps. */
@Composable
private fun FocusModeCard(modifier: Modifier = Modifier) {
    val p = palette
    val context = LocalContext.current
    var now by remember { mutableStateOf(System.currentTimeMillis()) }
    var active by remember { mutableStateOf(FocusMode.isActive(context)) }
    LaunchedEffect(Unit) {
        while (true) {
            now = System.currentTimeMillis()
            val still = FocusMode.isActive(context, now)
            if (active != still) active = still
            delay(1_000)
        }
    }
    val remaining = if (active) FocusMode.remainingMillis(context, now) else 0L
    val seconds = ((remaining + 999) / 1000).coerceAtLeast(0)
    val countdown = String.format(Locale.US, "%d:%02d", seconds / 60, seconds % 60)
    CardGroup(
        title = "Focus mode",
        footer = "Blocks distracting apps for 30 minutes. Phone, Messages, Contacts, Clock, Calculator, Settings and Netlock stay usable.",
        modifier = modifier
    ) {
        StatusRow(
            symbol = Icons.Rounded.Timer,
            title = if (active) "Focus is on" else "Focus is off",
            value = if (active) "Ends in $countdown" else "Off",
            isOn = active
        )
        Hairline()
        if (active) {
            GlassButton(
                text = "End focus",
                onClick = {
                    FocusMode.stop(context)
                    active = false
                    now = System.currentTimeMillis()
                },
                prominent = false
            )
        } else {
            GlassButton(
                text = "Start 30-minute focus",
                onClick = {
                    FocusMode.start(context, FocusMode.DEFAULT_MINUTES)
                    now = System.currentTimeMillis()
                    active = true
                },
                icon = Icons.Rounded.Timer
            )
        }
    }
}

/** Read-only summary for a child phone when the parent set "Only parent
 *  changes settings". It shows what is blocked, time limits and permissions. */
@Composable
private fun ParentLockedSummary(state: MainViewModel.UiState) {
    val labels = remember(state.managedApps) {
        state.managedApps.associate { it.packageName to it.label }
    }
    val limited = remember(state.appLimits) {
        state.appLimits.entries.sortedByDescending { it.value }
    }
    val on = stringResource(R.string.status_on)
    val off = stringResource(R.string.status_off)

    CardGroup(
        title = stringResource(R.string.parent_locked_blocked),
        footer = stringResource(R.string.parent_locked_footer)
    ) {
        StatusRow(
            Icons.Rounded.Shield,
            stringResource(R.string.layer_adult),
            if (state.adultFilter && state.running) on else off,
            state.adultFilter && state.running
        )
        Hairline()
        StatusRow(
            Icons.Rounded.Language,
            stringResource(R.string.parent_locked_safe_search),
            if (state.safeSearch) on else off,
            state.safeSearch
        )
        Hairline()
        StatusRow(
            Icons.Rounded.Language,
            stringResource(R.string.parent_locked_sites),
            state.sites.size.toString()
        )
        Hairline()
        StatusRow(
            Icons.Rounded.Key,
            stringResource(R.string.parent_locked_words),
            state.keywords.size.toString()
        )
        Hairline()
        val lockedApps = (state.selectedApps + state.parentBlockedApps).distinct()
        StatusRow(
            Icons.Rounded.Lock,
            stringResource(R.string.layer_locked),
            if (lockedApps.isEmpty()) stringResource(R.string.status_none) else lockedApps.size.toString(),
            lockedApps.isNotEmpty()
        )
    }

    CardGroup(
        title = stringResource(R.string.parent_locked_limits),
        footer = stringResource(R.string.parent_locked_footer)
    ) {
        if (limited.isEmpty()) {
            StatusRow(
                Icons.Rounded.Timer,
                stringResource(R.string.parent_locked_limits_title),
                stringResource(R.string.status_none)
            )
        } else {
            limited.forEachIndexed { index, entry ->
                if (index > 0) Hairline()
                StatusRow(
                    Icons.Rounded.Timer,
                    labels[entry.key] ?: entry.key,
                    stringResource(R.string.limits_rule_after, durationLabel(entry.value)),
                    true
                )
            }
        }
        Hairline()
        StatusRow(
            Icons.Rounded.CalendarMonth,
            stringResource(R.string.schedule_section_title),
            if (state.appScheduleOn) "${Schedule.label(state.appScheduleStart)}–${Schedule.label(state.appScheduleEnd)}" else off,
            state.appScheduleOn
        )
        Hairline()
        StatusRow(
            Icons.Rounded.Timer,
            stringResource(R.string.parent_locked_quiet_hours),
            if (state.scheduleOn) "${Schedule.label(state.scheduleStart)}–${Schedule.label(state.scheduleEnd)}" else off,
            state.scheduleOn
        )
    }

    CardGroup(
        title = stringResource(R.string.parent_locked_permissions),
        footer = stringResource(R.string.parent_locked_footer)
    ) {
        StatusRow(
            Icons.Rounded.Shield,
            stringResource(R.string.limits_usage_access),
            if (state.usageAccess) on else off,
            state.usageAccess
        )
        Hairline()
        StatusRow(
            Icons.Rounded.Lock,
            stringResource(R.string.parent_locked_app_lock),
            if (state.appLockService) on else off,
            state.appLockService
        )
        Hairline()
        StatusRow(
            Icons.Rounded.People,
            stringResource(R.string.parent_locked_parent_link),
            state.family.parentName ?: stringResource(R.string.parent_locked_linked),
            state.family.linked
        )
        Hairline()
        StatusRow(
            Icons.Rounded.Key,
            stringResource(R.string.row_parent_pin),
            if (state.pinSet) stringResource(R.string.value_set) else stringResource(R.string.value_not_set),
            state.pinSet
        )
    }
}

@Composable
private fun WeeklyReportCard(
    days: List<Stats.Day>,
    lastWeek: Long,
    queriesToday: Long,
    blockedToday: Long,
    onOpenReport: () -> Unit,
    modifier: Modifier = Modifier
) {
    val p = palette
    val maxBlocked = maxOf(days.maxOfOrNull { it.blocked } ?: 0L, 1L)
    val total = days.sumOf { it.blocked }
    val change = total - lastWeek
    CardGroup(
        title = stringResource(R.string.weekly_title),
        footer = stringResource(R.string.weekly_footer),
        modifier = modifier
    ) {
        StatusRow(
            symbol = Icons.Rounded.Language,
            title = stringResource(R.string.stat_queries_today),
            value = queriesToday.toString()
        )
        Hairline()
        StatusRow(
            symbol = Icons.Rounded.Shield,
            title = stringResource(R.string.stat_blocked_today),
            value = blockedToday.toString()
        )
        Hairline()
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            days.forEach { day ->
                val barHeight = (6 + (58 * day.blocked / maxBlocked).toInt()).dp
                Column(
                    modifier = Modifier.weight(1f),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Bottom
                ) {
                    Text(
                        day.blocked.toString(),
                        color = p.body,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1
                    )
                    Spacer(Modifier.height(4.dp))
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(barHeight)
                            .background(
                                if (day.blocked > 0) p.accent else p.track,
                                RoundedCornerShape(50)
                            )
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        day.label,
                        color = p.body,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
            }
        }
        Hairline()
        StatusRow(
            symbol = Icons.Rounded.Shield,
            title = stringResource(R.string.weekly_blocked_week),
            value = total.toString()
        )
        Hairline()
        StatusRow(
            symbol = Icons.Rounded.CalendarMonth,
            title = stringResource(R.string.report_last_week),
            value = lastWeek.toString()
        )
        StatusRow(
            symbol = Icons.Rounded.Timer,
            title = stringResource(R.string.report_change),
            value = when {
                change > 0 -> stringResource(R.string.report_change_more, change)
                change < 0 -> stringResource(R.string.report_change_less, -change)
                else -> stringResource(R.string.report_change_same)
            },
            isOn = if (change == 0L) null else change < 0
        )
        Hairline()
        CardRow(
            symbol = Icons.Rounded.Language,
            title = stringResource(R.string.report_open),
            showsChevron = true,
            onClick = onOpenReport
        )
    }
}

/** The child's own week: days inside the daily limit and focus sessions. */
@Composable
private fun WeekReportCard(
    days: List<Stats.Day>,
    onOpenTab: () -> Unit,
    modifier: Modifier = Modifier
) {
    val p = palette
    val focusMinutes = days.sumOf { it.focusMinutes }
    val focusSessions = days.sumOf { it.focusSessions }
    val metDays = days.count { it.goalMet }
    val hasLimit = days.any { it.limitMinutes > 0 }
    val measured = days.any { it.usageMeasured }
    val streak = Stats.goalStreak()
    val today = days.lastOrNull()
    CardGroup(
        title = stringResource(R.string.week_title),
        footer = stringResource(R.string.week_footer),
        modifier = modifier
    ) {
        StatusRow(
            symbol = Icons.Rounded.Shield,
            title = stringResource(R.string.stat_blocked_today),
            value = (today?.blocked ?: 0L).toString()
        )
        if (today != null && today.limitMinutes > 0) {
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Timer,
                title = stringResource(R.string.week_screen_time_today),
                value = if (today.usageMeasured) {
                    stringResource(R.string.week_screen_time_value, today.screenMinutes, today.limitMinutes)
                } else {
                    stringResource(R.string.week_limit_only, today.limitMinutes)
                },
                isOn = if (today.usageMeasured) today.goalMet else null
            )
        }
        Hairline()
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.Top
        ) {
            days.forEach { day ->
                val tint = when {
                    day.goalMet -> p.accent
                    day.limitMinutes > 0 -> p.red
                    else -> p.body.copy(alpha = 0.5f)
                }
                val icon = when {
                    day.goalMet -> Icons.Rounded.CheckCircle
                    day.limitMinutes > 0 && day.usageMeasured -> Icons.Rounded.Cancel
                    else -> Icons.Rounded.Remove
                }
                val description = when {
                    day.goalMet -> stringResource(R.string.week_day_inside, day.label)
                    day.limitMinutes > 0 && day.usageMeasured -> stringResource(R.string.week_day_over, day.label)
                    else -> stringResource(R.string.week_day_no_limit, day.label)
                }
                Column(
                    modifier = Modifier.weight(1f).semantics(mergeDescendants = true) {
                        contentDescription = description
                    },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
                    Text(
                        day.label,
                        color = p.body,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
            }
        }
        Hairline()
        StatusRow(
            symbol = Icons.Rounded.CheckCircle,
            title = stringResource(R.string.week_days_inside),
            value = if (hasLimit && measured) {
                stringResource(R.string.week_days_count, metDays)
            } else {
                stringResource(R.string.week_no_limit)
            },
            isOn = if (metDays > 0) true else null
        )
        Hairline()
        StatusRow(
            symbol = Icons.Rounded.Timer,
            title = stringResource(R.string.week_focus_this_week),
            value = if (focusSessions > 0) {
                stringResource(R.string.week_focus_value, focusMinutes, focusSessions)
            } else {
                stringResource(R.string.week_focus_none)
            },
            isOn = null
        )
        if (streak > 0) {
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.LocalFireDepartment,
                title = stringResource(R.string.week_goal_streak),
                value = stringResource(R.string.week_streak_value, streak),
                isOn = true
            )
        }
        Hairline()
        CardRow(
            symbol = Icons.Rounded.CalendarMonth,
            title = stringResource(R.string.week_open_limits),
            showsChevron = true,
            onClick = onOpenTab
        )
    }
}

/** Today's top blocked sites and top used apps, off the dashboard. */
@Composable
private fun ReportDialog(
    topHosts: List<Stats.HostCount>,
    topApps: List<AppRules.UsedApp>,
    usageAccess: Boolean,
    onDismiss: () -> Unit
) {
    val p = palette
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        NetlockBackdrop {
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
                Row(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp)
                        .padding(top = 12.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        stringResource(R.string.report_title),
                        color = p.ink,
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.weight(1f)
                    )
                    GlassButton(
                        text = stringResource(R.string.action_done),
                        onClick = onDismiss,
                        prominent = false,
                        modifier = Modifier.width(100.dp)
                    )
                }
                LazyColumn(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .weight(1f)
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                    contentPadding = PaddingValues(bottom = 24.dp)
                ) {
                    item {
                        CardGroup(title = stringResource(R.string.report_top_sites)) {
                            if (topHosts.isEmpty()) {
                                Text(stringResource(R.string.report_none), color = p.body, fontSize = 13.sp)
                            } else {
                                topHosts.forEachIndexed { index, entry ->
                                    if (index > 0) Hairline()
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                                    ) {
                                        Text(
                                            entry.host,
                                            color = p.ink,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 1,
                                            modifier = Modifier.weight(1f)
                                        )
                                        Text(
                                            entry.count.toString(),
                                            color = p.body,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Bold
                                        )
                                    }
                                }
                            }
                        }
                    }
                    item {
                        CardGroup(title = stringResource(R.string.report_top_apps)) {
                            when {
                                !usageAccess -> Text(
                                    stringResource(R.string.report_apps_need_usage),
                                    color = p.body,
                                    fontSize = 13.sp
                                )
                                topApps.isEmpty() -> Text(
                                    stringResource(R.string.report_none),
                                    color = p.body,
                                    fontSize = 13.sp
                                )
                                else -> topApps.forEachIndexed { index, app ->
                                    if (index > 0) Hairline()
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                                    ) {
                                        Text(
                                            app.label,
                                            color = p.ink,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 1,
                                            modifier = Modifier.weight(1f)
                                        )
                                        val minutes = (app.millis / 60_000L).coerceAtLeast(1L)
                                        Text(
                                            if (minutes >= 60) {
                                                stringResource(R.string.report_usage_hours, (minutes / 60).toInt(), (minutes % 60).toInt())
                                            } else {
                                                stringResource(R.string.report_usage_minutes, minutes.toInt())
                                            },
                                            color = p.body,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Bold
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Blockers

@Composable
fun BlockersScreen(
    state: MainViewModel.UiState,
    onRefresh: () -> Unit,
    onEnableAdmin: () -> Unit,
    onEnableAppLock: () -> Unit,
    onAppsLock: (Boolean) -> Unit,
    onToggleApp: (String) -> Unit,
    onAlwaysOn: (Boolean) -> Unit,
    onLockNow: () -> Unit,
    onAdultFilter: (Boolean) -> Unit,
    onGamblingFilter: (Boolean) -> Unit,
    onSafeSearch: (Boolean) -> Unit,
    onOpenUsageAccess: () -> Unit,
    onSetAppLimit: (String, Int?) -> Unit,
    onSetScheduleEnabled: (Boolean) -> Unit,
    onSetScheduleTime: (Int, Int) -> Unit,
    onSetScheduleApps: (Set<String>) -> Unit,
    onSetQuietEnabled: (Boolean) -> Unit,
    onSetQuietStart: (Int) -> Unit,
    onSetQuietEnd: (Int) -> Unit,
    onAddSite: (String) -> Unit,
    onRemoveSite: (String) -> Unit,
    onAddKeyword: (String) -> Unit,
    onRemoveKeyword: (String) -> Unit
) {
    val p = palette
    val context = LocalContext.current
    var showPicker by remember { mutableStateOf(false) }
    var showLimits by remember { mutableStateOf(false) }
    var showScheduleApps by remember { mutableStateOf(false) }
    // Keeps the "time left today" numbers fresh while the screen is open.
    var usageTick by remember { mutableStateOf(0L) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(20_000)
            usageTick = System.currentTimeMillis()
        }
    }
    val canLock = state.owner || state.appLockService
    val appLabels = remember(state.managedApps) {
        state.managedApps.associate { it.packageName to it.label }
    }
    val limitedApps = remember(state.appLimits) {
        state.appLimits.entries.sortedByDescending { it.value }
    }
    val lockedPackages = (state.selectedApps + state.parentBlockedApps).distinct()
    val appsLockOn = state.appsLocked || state.parentBlockedApps.isNotEmpty()
    val controlsOn = listOf(
        appsLockOn,
        state.appLimits.isNotEmpty(),
        state.appScheduleOn
    ).count { it }
    val controlsLabel = if (controlsOn == 0) {
        stringResource(R.string.blockers_controls_none)
    } else {
        stringResource(R.string.blockers_controls_on, controlsOn)
    }
    val subtitle = (if (state.running) {
        stringResource(R.string.browser_sub_on)
    } else {
        stringResource(R.string.browser_sub_off)
    }) + " · " + controlsLabel

    LazyScreenScaffold(
        symbol = Icons.Rounded.Lock,
        title = stringResource(R.string.tab_blockers),
        subtitle = subtitle,
        onReload = onRefresh,
        isBusy = false
    ) {
        item(key = "filters") {
        CardGroup(
            title = stringResource(R.string.section_filters),
            modifier = Modifier.cardEntrance(0)
        ) {
            CardToggle(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.layer_adult),
                subtitle = when {
                    !state.adultFilter -> stringResource(R.string.adult_toggle_sub_off)
                    state.running -> stringResource(R.string.adult_toggle_sub_on)
                    else -> stringResource(R.string.adult_toggle_sub_wait)
                },
                isOn = state.adultFilter,
                onChange = onAdultFilter
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Casino,
                title = stringResource(R.string.layer_gambling),
                subtitle = when {
                    !state.gamblingFilter -> stringResource(R.string.gambling_toggle_sub_off)
                    state.running -> stringResource(R.string.gambling_toggle_sub_on)
                    else -> stringResource(R.string.gambling_toggle_sub_wait)
                },
                isOn = state.gamblingFilter,
                onChange = onGamblingFilter
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Language,
                title = stringResource(R.string.safe_search_title),
                subtitle = stringResource(
                    if (state.safeSearch) R.string.safe_search_sub_on
                    else R.string.safe_search_sub_off
                ),
                isOn = state.safeSearch,
                onChange = onSafeSearch
            )
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Key,
                title = stringResource(R.string.layer_keyword),
                value = stringResource(R.string.status_on),
                isOn = true
            )
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Language,
                title = stringResource(R.string.layer_browsers),
                value = if (state.running) stringResource(R.string.status_filtered) else stringResource(R.string.status_off),
                isOn = state.running
            )
        }
        }

        item(key = "blocking_apps") {
        CardGroup(
            title = stringResource(R.string.blocking_apps),
            modifier = Modifier.cardEntrance(1)
        ) {
            CardRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.onb_apps_value),
                value = if (lockedPackages.isEmpty()) {
                    stringResource(R.string.apps_none_selected)
                } else {
                    stringResource(R.string.apps_selected_count, lockedPackages.size)
                },
                showsChevron = true,
                onClick = { showPicker = true }
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.toggle_lock_apps),
                subtitle = stringResource(R.string.toggle_lock_sub),
                isOn = appsLockOn,
                onChange = onAppsLock,
                isEnabled = state.owner || state.appLockService || state.parentBlockedApps.isNotEmpty()
            )
        }
        }

        item(key = "sites_words") {
        CardGroup(
            title = stringResource(R.string.section_sites_keywords),
            modifier = Modifier.cardEntrance(2)
        ) {
            Text(
                stringResource(R.string.blocking_sites),
                color = p.ink,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold
            )
            if (state.sites.isNotEmpty()) {
                // Bounded height: the list scrolls on its own, so 50 sites do not
                // make the card grow without a limit.
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 320.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    itemsIndexed(state.sites, key = { _, site -> site }) { _, site ->
                        ListRow(
                            symbol = Icons.Rounded.Language,
                            text = site,
                            removeLabel = stringResource(R.string.sites_remove, site),
                            onRemove = { onRemoveSite(site) }
                        )
                    }
                }
            }
            AddRow(
                placeholder = stringResource(R.string.sites_placeholder),
                addLabel = stringResource(R.string.sites_add),
                keyboardType = KeyboardType.Uri,
                onAdd = onAddSite
            )
            Hairline()
            Text(
                stringResource(R.string.blocking_words),
                color = p.ink,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    stringResource(R.string.keywords_built_in),
                    color = p.ink,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    stringResource(R.string.browser_keywords_detail, Keywords.defaults.size),
                    color = p.body,
                    fontSize = 13.sp
                )
            }
            if (state.keywords.isNotEmpty()) {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 320.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    itemsIndexed(state.keywords, key = { _, keyword -> keyword }) { _, keyword ->
                        ListRow(
                            symbol = Icons.Rounded.Shield,
                            text = keyword,
                            removeLabel = stringResource(R.string.keywords_remove, keyword),
                            onRemove = { onRemoveKeyword(keyword) }
                        )
                    }
                }
            }
            AddRow(
                placeholder = stringResource(R.string.keywords_placeholder),
                addLabel = stringResource(R.string.keywords_add),
                keyboardType = KeyboardType.Ascii,
                onAdd = onAddKeyword
            )
        }
        }

        item(key = "limits") {
        CardGroup(
            title = stringResource(R.string.limits_section_title),
            footer = stringResource(R.string.limits_footer),
            modifier = Modifier.cardEntrance(3)
        ) {
            if (!state.appLockService) {
                NoticeCard(
                    symbol = Icons.Rounded.Warning,
                    title = stringResource(R.string.app_lock_service_title),
                    message = stringResource(R.string.limits_need_service)
                )
                Hairline()
            }
            if (!state.usageAccess) {
                NoticeCard(
                    symbol = Icons.Rounded.Timer,
                    title = stringResource(R.string.limits_usage_access),
                    message = stringResource(R.string.limits_usage_needed)
                )
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Timer,
                    title = stringResource(R.string.limits_usage_grant),
                    showsChevron = false,
                    onClick = onOpenUsageAccess
                )
            } else {
                StatusRow(
                    symbol = Icons.Rounded.Timer,
                    title = stringResource(R.string.limits_usage_access),
                    value = stringResource(R.string.status_on),
                    isOn = true
                )
            }
            Hairline()
            CardRow(
                symbol = Icons.Rounded.Timer,
                title = stringResource(R.string.limits_apps_row),
                value = if (state.appLimits.isEmpty()) {
                    stringResource(R.string.limits_apps_none)
                } else {
                    stringResource(R.string.limits_apps_count, state.appLimits.size)
                },
                onClick = if (state.usageAccess) {
                    { showLimits = true }
                } else {
                    null
                }
            )
            if (limitedApps.isNotEmpty()) {
                Hairline()
                val remainingByApp = remember(state.appLimits, state.usageAccess, usageTick) {
                    limitedApps.associate { entry ->
                        entry.key to remainingLimitMinutes(context, entry.key, entry.value)
                    }
                }
                limitedApps.take(3).forEachIndexed { index, entry ->
                    if (index > 0) Hairline()
                    val remaining = remainingByApp[entry.key]
                    StatusRow(
                        symbol = Icons.Rounded.Timer,
                        title = appLabels[entry.key] ?: entry.key,
                        value = when {
                            !state.usageAccess || remaining == null -> stringResource(
                                R.string.limits_rule_after,
                                durationLabel(entry.value)
                            )
                            remaining <= 0 -> stringResource(R.string.limits_reached_today)
                            else -> stringResource(R.string.limits_time_left, durationLabel(remaining))
                        },
                        isOn = remaining == null || remaining > 0
                    )
                }
                if (limitedApps.size > 3) {
                    Hairline()
                    CardRow(
                        symbol = Icons.Rounded.Timer,
                        title = stringResource(R.string.limits_more, limitedApps.size - 3),
                        onClick = if (state.usageAccess) {
                            { showLimits = true }
                        } else {
                            null
                        }
                    )
                }
            }
        }

        }

        item(key = "schedules") {
        CardGroup(
            title = stringResource(R.string.schedule_section_title),
            footer = stringResource(R.string.schedule_footer),
            modifier = Modifier.cardEntrance(4)
        ) {
            CardToggle(
                symbol = Icons.Rounded.CalendarMonth,
                title = stringResource(R.string.schedule_toggle),
                subtitle = stringResource(
                    R.string.schedule_toggle_sub,
                    Schedule.label(state.appScheduleStart),
                    Schedule.label(state.appScheduleEnd)
                ),
                isOn = state.appScheduleOn,
                onChange = onSetScheduleEnabled,
                isEnabled = state.appLockService
            )
            Hairline()
            ScheduleTimeRow(
                label = stringResource(R.string.app_schedule_start, Schedule.label(state.appScheduleStart)),
                minute = state.appScheduleStart
            ) { next -> onSetScheduleTime(next, state.appScheduleEnd) }
            ScheduleTimeRow(
                label = stringResource(R.string.app_schedule_end, Schedule.label(state.appScheduleEnd)),
                minute = state.appScheduleEnd
            ) { next -> onSetScheduleTime(state.appScheduleStart, next) }
            Hairline()
            CardRow(
                symbol = Icons.Rounded.CalendarMonth,
                title = stringResource(R.string.schedule_apps),
                value = if (state.appScheduleApps.isEmpty()) {
                    stringResource(R.string.schedule_apps_none)
                } else {
                    stringResource(R.string.schedule_apps_count, state.appScheduleApps.size)
                },
                onClick = { showScheduleApps = true }
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.quiet_title),
                subtitle = if (state.scheduleOn) {
                    stringResource(
                        R.string.quiet_on,
                        Schedule.label(state.scheduleStart),
                        Schedule.label(state.scheduleEnd)
                    )
                } else {
                    stringResource(R.string.quiet_body)
                },
                isOn = state.scheduleOn,
                onChange = onSetQuietEnabled
            )
            Hairline()
            ScheduleTimeRow(
                label = stringResource(R.string.quiet_start, Schedule.label(state.scheduleStart)),
                minute = state.scheduleStart
            ) { next -> onSetQuietStart(next) }
            ScheduleTimeRow(
                label = stringResource(R.string.quiet_end, Schedule.label(state.scheduleEnd)),
                minute = state.scheduleEnd
            ) { next -> onSetQuietEnd(next) }
        }
        }

        // Only shown when a service that is needed is off.
        if (!state.owner && (!state.adminActive || !state.appLockService)) {
            item(key = "access") {
                CardGroup(
                    title = stringResource(R.string.section_access),
                    footer = stringResource(
                        if (!state.appLockService && Prefs.appLockServiceWanted) R.string.app_lock_service_lost_body
                        else R.string.managed_off_body
                    ),
                    modifier = Modifier.cardEntrance(5)
                ) {
                    if (state.adminActive) {
                        StatusRow(
                            symbol = Icons.Rounded.Shield,
                            title = stringResource(R.string.admin_title),
                            value = stringResource(R.string.status_on),
                            isOn = true
                        )
                    } else {
                        CardRow(
                            symbol = Icons.Rounded.Shield,
                            title = stringResource(R.string.admin_turn_on),
                            showsChevron = false,
                            onClick = onEnableAdmin
                        )
                    }
                    Hairline()
                    if (state.appLockService) {
                        StatusRow(
                            symbol = Icons.Rounded.Lock,
                            title = stringResource(R.string.app_lock_service_title),
                            value = stringResource(R.string.status_on),
                            isOn = true
                        )
                    } else {
                        CardRow(
                            symbol = Icons.Rounded.Lock,
                            title = stringResource(R.string.app_lock_service_turn_on),
                            showsChevron = false,
                            onClick = onEnableAppLock
                        )
                    }
                }
            }
        }

        if (state.owner || state.adminActive || state.appLockService) {
            item(key = "this_app") {
                CardGroup(
                    title = stringResource(R.string.section_this_app),
                    footer = stringResource(R.string.this_app_footer),
                    modifier = Modifier.cardEntrance(6)
                ) {
                    if (state.owner) {
                        CardToggle(
                            symbol = Icons.Rounded.Lock,
                            title = stringResource(R.string.managed_always_on),
                            isOn = state.alwaysOn,
                            onChange = onAlwaysOn,
                            isEnabled = true
                        )
                        Hairline()
                    }
                    CardRow(
                        symbol = Icons.Rounded.Lock,
                        title = stringResource(R.string.managed_lock_now),
                        showsChevron = false,
                        onClick = onLockNow
                    )
                }
            }
        }
    }

    if (showPicker) {
        AppPickerDialog(
            state = state,
            onToggleApp = onToggleApp,
            onDismiss = { showPicker = false }
        )
    }

    if (showLimits) {
        AppLimitsDialog(
            state = state,
            onSetLimit = onSetAppLimit,
            onDismiss = { showLimits = false }
        )
    }

    if (showScheduleApps) {
        ScheduleAppsDialog(
            state = state,
            onSetApps = onSetScheduleApps,
            onDismiss = { showScheduleApps = false }
        )
    }
}

/** Minutes left today for one limited app. 0 means the limit is reached. */
private fun remainingLimitMinutes(
    context: android.content.Context,
    packageName: String,
    limitMinutes: Int
): Int {
    val used = AppRules.usedTodayMillis(context, packageName)
    val leftMs = limitMinutes * 60_000L - used
    return if (leftMs <= 0) 0 else ((leftMs + 59_999L) / 60_000L).toInt()
}

private data class ScheduleTimeLeft(val active: Boolean, val minutes: Int)

/** Time until the schedule window ends (when active) or starts (when not). */
private fun scheduleTimeLeft(start: Int, end: Int, now: Long): ScheduleTimeLeft {
    val calendar = java.util.Calendar.getInstance().apply { timeInMillis = now }
    val minute = calendar.get(java.util.Calendar.HOUR_OF_DAY) * 60 + calendar.get(java.util.Calendar.MINUTE)
    val active = if (start < end) {
        minute >= start && minute < end
    } else {
        minute >= start || minute < end
    }
    val diff = if (active) (end - minute + 1440) % 1440 else (start - minute + 1440) % 1440
    return ScheduleTimeLeft(active, if (diff == 0) 1440 else diff)
}

@Composable
private fun durationLabel(minutes: Int): String {
    val hours = minutes / 60
    val rest = minutes % 60
    return when {
        hours == 0 -> stringResource(R.string.duration_minutes, rest)
        rest == 0 -> stringResource(R.string.duration_hours, hours)
        else -> stringResource(R.string.duration_hours_minutes, hours, rest)
    }
}

@Composable
private fun StepButton(text: String, description: String, onClick: () -> Unit) {
    val p = palette
    Box(
        modifier = Modifier
            .size(36.dp)
            .semantics { contentDescription = description }
            .background(p.surface, RoundedCornerShape(RadiusSmall))
            .pressable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Text(text, color = p.ink, fontSize = 18.sp, fontWeight = FontWeight.Bold)
    }
}

/** Case-insensitive label filter shared by the app pickers. */
private fun filterApps(apps: List<AdminManager.ManagedApp>, query: String): List<AdminManager.ManagedApp> {
    val q = query.trim()
    return if (q.isEmpty()) apps else apps.filter { it.label.contains(q, ignoreCase = true) }
}

@Composable
private fun ScheduleTimeRow(label: String, minute: Int, onChange: (Int) -> Unit) {
    val p = palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        SymbolTile(Icons.Rounded.CalendarMonth, tint = p.body)
        Text(
            label,
            color = p.ink,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.weight(1f)
        )
        val earlier = stringResource(R.string.step_decrease)
        val later = stringResource(R.string.step_increase)
        StepButton("−", earlier) { onChange((minute - 30 + 1440) % 1440) }
        StepButton("+", later) { onChange((minute + 30) % 1440) }
    }
}

@Composable
private fun AppLimitsDialog(
    state: MainViewModel.UiState,
    onSetLimit: (String, Int?) -> Unit,
    onDismiss: () -> Unit
) {
    val p = palette
    val context = LocalContext.current
    var usageTick by remember { mutableStateOf(0L) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(20_000)
            usageTick = System.currentTimeMillis()
        }
    }
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        NetlockBackdrop {
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
                Row(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp)
                        .padding(top = 12.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        stringResource(R.string.limits_picker_title),
                        color = p.ink,
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.weight(1f)
                    )
                    GlassButton(
                        text = stringResource(R.string.action_done),
                        onClick = onDismiss,
                        prominent = false,
                        modifier = Modifier.width(100.dp)
                    )
                }
                var query by remember { mutableStateOf("") }
                val filtered = remember(state.managedApps, query) { filterApps(state.managedApps, query) }
                val earlier = stringResource(R.string.step_decrease)
                val later = stringResource(R.string.step_increase)
                Column(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .weight(1f)
                        .align(Alignment.CenterHorizontally),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    SearchField(
                        value = query,
                        onValueChange = { query = it },
                        placeholder = stringResource(R.string.picker_search_placeholder),
                        clearLabel = stringResource(R.string.search_clear),
                        modifier = Modifier.padding(horizontal = 20.dp)
                    )
                    SectionCard(
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = 20.dp)
                    ) {
                        when {
                            state.managedApps.isEmpty() -> EmptyLine(stringResource(R.string.managed_apps_empty))
                            filtered.isEmpty() -> Text(
                                stringResource(R.string.picker_no_results),
                                color = p.body,
                                fontSize = 14.sp
                            )
                            else -> LazyColumn(
                                modifier = Modifier.fillMaxWidth().weight(1f),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                itemsIndexed(filtered, key = { _, app -> app.packageName }) { index, app ->
                                    val minutes = state.appLimits[app.packageName]
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Row(
                                            modifier = Modifier
                                                .weight(1f)
                                                .pressable {
                                                    onSetLimit(
                                                        app.packageName,
                                                        if (minutes == null) AppRules.DEFAULT_MINUTES else null
                                                    )
                                                }
                                                .padding(vertical = 4.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                                        ) {
                                            Checkbox(
                                                checked = minutes != null,
                                                onCheckedChange = null,
                                                colors = CheckboxDefaults.colors(checkedColor = p.accent)
                                            )
                                            Column(Modifier.weight(1f)) {
                                                Text(app.label, color = p.ink, fontSize = 15.sp)
                                                if (minutes != null) {
                                                    Text(
                                                        stringResource(R.string.limits_minutes, minutes),
                                                        color = p.body,
                                                        fontSize = 12.sp,
                                                        fontWeight = FontWeight.SemiBold
                                                    )
                                                    if (state.usageAccess) {
                                                        val remaining = remember(minutes, usageTick) {
                                                            remainingLimitMinutes(context, app.packageName, minutes)
                                                        }
                                                        Text(
                                                            if (remaining <= 0) {
                                                                stringResource(R.string.limits_reached_today)
                                                            } else {
                                                                stringResource(
                                                                    R.string.limits_time_left,
                                                                    durationLabel(remaining)
                                                                )
                                                            },
                                                            color = if (remaining <= 0) p.red else p.accent,
                                                            fontSize = 12.sp,
                                                            fontWeight = FontWeight.SemiBold
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                        if (minutes != null) {
                                            StepButton("−", earlier) {
                                                onSetLimit(
                                                    app.packageName,
                                                    (minutes - AppRules.STEP).coerceAtLeast(AppRules.MIN_MINUTES)
                                                )
                                            }
                                            StepButton("+", later) {
                                                onSetLimit(
                                                    app.packageName,
                                                    (minutes + AppRules.STEP).coerceAtMost(AppRules.MAX_MINUTES)
                                                )
                                            }
                                        }
                                    }
                                    if (index != filtered.lastIndex) Hairline()
                                }
                            }
                        }
                    }
                    Text(
                        stringResource(R.string.limits_picker_footer),
                        color = p.body,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 24.dp).padding(bottom = 12.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun ScheduleAppsDialog(
    state: MainViewModel.UiState,
    onSetApps: (Set<String>) -> Unit,
    onDismiss: () -> Unit
) {
    val p = palette
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        NetlockBackdrop {
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
                Row(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp)
                        .padding(top = 12.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        stringResource(R.string.schedule_picker_title),
                        color = p.ink,
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.weight(1f)
                    )
                    GlassButton(
                        text = stringResource(R.string.action_done),
                        onClick = onDismiss,
                        prominent = false,
                        modifier = Modifier.width(100.dp)
                    )
                }
                var query by remember { mutableStateOf("") }
                val filtered = remember(state.managedApps, query) { filterApps(state.managedApps, query) }
                Column(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .weight(1f)
                        .align(Alignment.CenterHorizontally),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    SearchField(
                        value = query,
                        onValueChange = { query = it },
                        placeholder = stringResource(R.string.picker_search_placeholder),
                        clearLabel = stringResource(R.string.search_clear),
                        modifier = Modifier.padding(horizontal = 20.dp)
                    )
                    SectionCard(
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = 20.dp)
                    ) {
                        when {
                            state.managedApps.isEmpty() -> EmptyLine(stringResource(R.string.managed_apps_empty))
                            filtered.isEmpty() -> Text(
                                stringResource(R.string.picker_no_results),
                                color = p.body,
                                fontSize = 14.sp
                            )
                            else -> LazyColumn(
                                modifier = Modifier.fillMaxWidth().weight(1f),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                itemsIndexed(filtered, key = { _, app -> app.packageName }) { index, app ->
                                    val checked = app.packageName in state.appScheduleApps
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .pressable {
                                                onSetApps(
                                                    if (checked) state.appScheduleApps - app.packageName
                                                    else state.appScheduleApps + app.packageName
                                                )
                                            }
                                            .padding(vertical = 6.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Checkbox(
                                            checked = checked,
                                            onCheckedChange = null,
                                            colors = CheckboxDefaults.colors(checkedColor = p.accent)
                                        )
                                        Text(
                                            app.label,
                                            color = p.ink,
                                            fontSize = 15.sp,
                                            modifier = Modifier.weight(1f)
                                        )
                                    }
                                    if (index != filtered.lastIndex) Hairline()
                                }
                            }
                        }
                    }
                    Text(
                        stringResource(R.string.schedule_picker_footer),
                        color = p.body,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 24.dp).padding(bottom = 12.dp)
                    )
                }
            }
        }
    }
}

/** A separate screen for choosing which apps are locked, like the iOS app picker. */
@Composable
fun AppPickerDialog(
    state: MainViewModel.UiState,
    onToggleApp: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val p = palette
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        NetlockBackdrop {
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
                Row(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .padding(horizontal = 20.dp)
                        .padding(top = 12.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        stringResource(R.string.picker_title),
                        color = p.ink,
                        fontSize = 24.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.weight(1f)
                    )
                    GlassButton(
                        text = stringResource(R.string.action_done),
                        onClick = onDismiss,
                        prominent = false,
                        modifier = Modifier.width(100.dp)
                    )
                }
                var query by remember { mutableStateOf("") }
                val filtered = remember(state.managedApps, query) { filterApps(state.managedApps, query) }
                Column(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .weight(1f)
                        .align(Alignment.CenterHorizontally),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    SearchField(
                        value = query,
                        onValueChange = { query = it },
                        placeholder = stringResource(R.string.picker_search_placeholder),
                        clearLabel = stringResource(R.string.search_clear),
                        modifier = Modifier.padding(horizontal = 20.dp)
                    )
                    SectionCard(
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = 20.dp)
                    ) {
                        when {
                            state.managedApps.isEmpty() -> EmptyLine(stringResource(R.string.managed_apps_empty))
                            filtered.isEmpty() -> Text(
                                stringResource(R.string.picker_no_results),
                                color = p.body,
                                fontSize = 14.sp
                            )
                            else -> LazyColumn(
                                modifier = Modifier.fillMaxWidth().weight(1f),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                itemsIndexed(filtered, key = { _, app -> app.packageName }) { index, app ->
                                    val checked = app.packageName in state.selectedApps ||
                                        app.packageName in state.parentBlockedApps
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .pressable { onToggleApp(app.packageName) }
                                            .padding(vertical = 6.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Checkbox(
                                            checked = checked,
                                            onCheckedChange = null,
                                            colors = CheckboxDefaults.colors(checkedColor = p.accent)
                                        )
                                        Text(
                                            app.label,
                                            color = p.ink,
                                            fontSize = 15.sp,
                                            modifier = Modifier.weight(1f)
                                        )
                                    }
                                    if (index != filtered.lastIndex) Hairline()
                                }
                            }
                        }
                    }
                    Text(
                        stringResource(R.string.picker_footer),
                        color = p.body,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 24.dp).padding(bottom = 12.dp)
                    )
                }
            }
        }
    }
}

@Composable
fun ListRow(
    symbol: androidx.compose.ui.graphics.vector.ImageVector,
    text: String,
    removeLabel: String,
    onRemove: () -> Unit
) {
    val p = palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(symbol, tint = p.body)
        Text(text, color = p.ink, fontSize = 15.sp, modifier = Modifier.weight(1f))
        Box(
            modifier = Modifier
                .size(32.dp)
                .pressable { onRemove() },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.Rounded.Close,
                contentDescription = removeLabel,
                tint = p.body.copy(alpha = 0.6f),
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
fun AddRow(
    placeholder: String,
    addLabel: String,
    keyboardType: KeyboardType,
    onAdd: (String) -> Unit
) {
    val p = palette
    var input by remember { mutableStateOf("") }
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(Icons.Rounded.Add, tint = p.body)
        Box(
            modifier = Modifier
                .weight(1f)
                .background(p.surface, RoundedCornerShape(RadiusSmall))
                .padding(horizontal = 12.dp, vertical = 10.dp)
        ) {
            if (input.isEmpty()) {
                Text(placeholder, color = p.body, fontSize = 15.sp)
            }
            BasicTextField(
                value = input,
                onValueChange = { input = it },
                singleLine = true,
                textStyle = TextStyle(color = p.ink, fontSize = 15.sp),
                cursorBrush = SolidColor(p.accent),
                keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
                modifier = Modifier.fillMaxWidth()
            )
        }
        val enabled = input.isNotBlank()
        Text(
            addLabel,
            color = if (enabled) p.accent else p.body.copy(alpha = 0.5f),
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier
                .pressable(enabled = enabled) {
                    onAdd(input)
                    input = ""
                }
                .padding(horizontal = 4.dp, vertical = 8.dp)
        )
    }
}

// MARK: - VPN

@Composable
private fun canaryLabel(result: Canary.Result): String = when (result) {
    Canary.Result.FILTERED -> stringResource(R.string.leak_confirmed)
    Canary.Result.LEAKING -> stringResource(R.string.leak_bypassed)
    Canary.Result.UNKNOWN -> stringResource(R.string.leak_not_tested)
}

@Composable
fun VpnScreen(
    state: MainViewModel.UiState,
    onRefresh: () -> Unit,
    onToggleFilter: (Boolean) -> Unit,
    onResume: () -> Unit,
    onPause: () -> Unit,
    onRemove: () -> Unit,
    onCheck: () -> Unit,
    onClearLog: () -> Unit,
    onAllowOtherVPN: (Boolean) -> Unit
) {
    val p = palette
    val subtitle = when {
        state.paused -> stringResource(R.string.summary_paused)
        state.revoked -> stringResource(
            if (state.allowOtherVPN) R.string.summary_bypassed else R.string.summary_bypassed_off
        )
        state.running -> stringResource(R.string.vpn_sub_connected)
        else -> stringResource(R.string.vpn_sub_off)
    }
    val tunnelValue = when {
        state.paused -> stringResource(R.string.status_paused)
        state.revoked -> stringResource(R.string.status_bypassed)
        state.running -> stringResource(R.string.status_connected)
        else -> stringResource(R.string.status_off)
    }

    ScreenScaffold(
        symbol = Icons.Rounded.Lock,
        title = stringResource(R.string.filter_title),
        subtitle = subtitle,
        onReload = onRefresh,
        isBusy = false
    ) {
        if (state.revoked) {
            CardGroup(
                title = stringResource(R.string.section_bypassed),
                footer = stringResource(
                    if (state.allowOtherVPN) R.string.bypassed_footer else R.string.bypassed_footer_off
                )
            ) {
                NoticeCard(
                    symbol = Icons.Rounded.Warning,
                    title = stringResource(R.string.warn_vpn_title),
                    message = stringResource(
                        if (state.allowOtherVPN) R.string.warn_vpn_body else R.string.warn_vpn_body_off
                    )
                )
                Hairline()
                GlassButton(
                    text = stringResource(R.string.action_take_back),
                    onClick = { onToggleFilter(true) },
                    prominent = false
                )
            }
        }

        CardGroup(
            title = stringResource(R.string.filter_title),
            footer = stringResource(R.string.vpn_footer)
        ) {
            CardToggle(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.vpn_toggle_title),
                subtitle = when {
                    state.paused -> stringResource(R.string.vpn_toggle_sub_paused)
                    state.running -> stringResource(R.string.vpn_toggle_sub_on)
                    else -> stringResource(R.string.vpn_toggle_sub_off)
                },
                isOn = state.running,
                onChange = onToggleFilter
            )
            Hairline()
            StatusRow(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.line_tunnel),
                value = tunnelValue,
                isOn = state.running
            )
            StatusRow(
                symbol = Icons.Rounded.Language,
                title = stringResource(R.string.line_resolver),
                value = stringResource(R.string.resolver_name),
                isOn = state.running
            )
            StatusRow(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.line_leak),
                value = canaryLabel(state.canary),
                isOn = state.canary == Canary.Result.FILTERED
            )
            Hairline()
            CardRow(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.action_run_leak),
                showsChevron = false,
                onClick = onCheck
            )
        }

        CardGroup(
            title = stringResource(R.string.section_tailnet),
            footer = stringResource(R.string.tailnet_footer)
        ) {
            CardToggle(
                symbol = Icons.Rounded.Language,
                title = stringResource(R.string.allow_other_vpn_title),
                subtitle = stringResource(
                    if (state.allowOtherVPN) R.string.allow_other_vpn_sub_on
                    else R.string.allow_other_vpn_sub_off
                ),
                isOn = state.allowOtherVPN,
                onChange = onAllowOtherVPN
            )
            Hairline()
            if (state.paused) {
                StatusRow(
                    symbol = Icons.Rounded.Pause,
                    title = stringResource(R.string.warn_paused_title),
                    value = stringResource(R.string.status_off),
                    isOn = false
                )
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.PlayArrow,
                    title = stringResource(R.string.action_resume),
                    showsChevron = false,
                    onClick = onResume
                )
            } else {
                val enabled = state.running || state.wanted
                CardRow(
                    symbol = Icons.Rounded.Pause,
                    title = stringResource(R.string.action_pause_vpn),
                    showsChevron = false,
                    tint = if (enabled) p.accent else p.body.copy(alpha = 0.4f),
                    onClick = if (enabled) onPause else null
                )
            }
        }

        if (state.events.isNotEmpty()) {
            val format = remember { SimpleDateFormat("d MMM HH:mm", Locale.getDefault()) }
            CardGroup(
                title = stringResource(R.string.log_title),
                footer = stringResource(R.string.tamper_footer)
            ) {
                state.events.take(5).forEach { event ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        SymbolTile(Icons.Rounded.Warning, tint = p.orange)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(event.detail, color = p.ink, fontSize = 14.sp)
                            Text(
                                format.format(Date(event.at)),
                                color = p.body,
                                fontSize = 12.sp
                            )
                        }
                    }
                }
                Hairline()
                GlassButton(
                    text = stringResource(R.string.action_clear_log),
                    onClick = onClearLog,
                    prominent = false
                )
            }
        }

        if (state.running || state.wanted) {
            CardGroup(
                title = stringResource(R.string.section_this_vpn),
                footer = stringResource(R.string.vpn_remove_footer)
            ) {
                CardRow(
                    symbol = Icons.Rounded.Delete,
                    title = stringResource(R.string.action_remove_vpn),
                    tint = p.red,
                    showsChevron = false,
                    onClick = onRemove
                )
            }
        }
    }
}

// MARK: - Settings

@Composable
fun SettingsScreen(
    state: MainViewModel.UiState,
    onRefresh: () -> Unit,
    onChangePin: () -> Unit,
    onRemovePin: () -> Unit,
    onSetPin: () -> Unit,
    onRecoverySetup: () -> Unit,
    onRecoveryShow: () -> Unit,
    onRecoveryRemove: () -> Unit,
    onOpenFamilyLink: () -> Unit,
    onAllowSystemSettings: () -> Unit,
    onRunSetup: () -> Unit
) {
    val p = palette

    ScreenScaffold(
        symbol = Icons.Rounded.Settings,
        title = stringResource(R.string.settings_title),
        subtitle = if (state.pinSet) {
            stringResource(R.string.settings_sub_pin_on)
        } else {
            stringResource(R.string.settings_sub_pin_off)
        },
        onReload = onRefresh,
        isBusy = false
    ) {
        CardGroup(
            title = stringResource(R.string.pin_title),
            footer = stringResource(R.string.settings_pin_footer)
        ) {
            if (state.pinSet) {
                StatusRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.pin_title),
                    value = stringResource(R.string.status_on),
                    isOn = true
                )
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.pin_change),
                    showsChevron = false,
                    onClick = onChangePin
                )
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.pin_turn_off),
                    tint = p.red,
                    showsChevron = false,
                    onClick = onRemovePin
                )
            } else {
                CardRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.pin_set_parent),
                    showsChevron = false,
                    onClick = onSetPin
                )
            }
        }

        CardGroup(
            title = stringResource(R.string.recovery_title),
            footer = stringResource(R.string.settings_recovery_footer)
        ) {
            if (state.recoverySet) {
                CardRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.recovery_show),
                    showsChevron = false,
                    onClick = onRecoveryShow
                )
                Hairline()
                CardRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.recovery_disable),
                    tint = p.red,
                    showsChevron = false,
                    onClick = onRecoveryRemove
                )
            } else {
                CardRow(
                    symbol = Icons.Rounded.Key,
                    title = stringResource(R.string.recovery_setup),
                    showsChevron = false,
                    onClick = onRecoverySetup
                )
            }
        }

        val family = state.family
        CardGroup(
            title = stringResource(R.string.family_title),
            footer = stringResource(R.string.family_footer)
        ) {
            StatusRow(
                symbol = Icons.Rounded.People,
                title = stringResource(R.string.family_title),
                value = if (family.linked) stringResource(R.string.status_on)
                else stringResource(R.string.family_not_linked),
                isOn = family.linked
            )
            Hairline()
            CardRow(
                symbol = Icons.Rounded.People,
                title = if (family.linked) stringResource(
                    R.string.family_open_linked,
                    family.parentName ?: stringResource(R.string.family_linked_default)
                ) else stringResource(R.string.family_open),
                showsChevron = true,
                onClick = onOpenFamilyLink
            )
        }

        FocusModeCard()

        CardGroup(
            title = stringResource(R.string.settings_system_title),
            footer = stringResource(R.string.settings_system_footer)
        ) {
            CardRow(
                symbol = Icons.Rounded.Settings,
                title = stringResource(R.string.settings_allow_title),
                value = stringResource(R.string.settings_allow_value),
                showsChevron = false,
                onClick = onAllowSystemSettings
            )
        }

        CardGroup(title = stringResource(R.string.onb_welcome_title)) {
            CardRow(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.action_run_setup_again),
                showsChevron = false,
                onClick = onRunSetup
            )
        }
    }
}
