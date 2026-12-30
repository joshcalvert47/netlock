package com.joshc.netlock.parent

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Casino
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.joshc.netlock.R
import com.joshc.netlock.ui.CardGroup
import com.joshc.netlock.ui.CardToggle
import com.joshc.netlock.ui.Hairline
import com.joshc.netlock.ui.MascotFace
import com.joshc.netlock.ui.MascotMood
import com.joshc.netlock.ui.NoticeCard
import com.joshc.netlock.ui.ScoreProgressBar
import com.joshc.netlock.ui.ScoreRing
import com.joshc.netlock.ui.SectionCard
import com.joshc.netlock.ui.StatusBadge
import com.joshc.netlock.ui.palette
import com.joshc.netlock.vm.MainViewModel

/**
 * Protection for the parent's own phone. One simple page with the dashboard
 * and controls. No PIN prompts and no settings.
 */
@Composable
fun ParentOwnProtection(
    model: MainViewModel,
    onTurnOn: () -> Unit,
    onResume: () -> Unit
) {
    val state by model.state.collectAsStateWithLifecycle()
    val p = palette

    val adultOn = state.adultFilter && state.running
    val activeLayers = listOf(adultOn, true, state.running, state.running, state.pinSet).count { it }
    val score = activeLayers * 20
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
    val lockedOn = state.appsLocked || state.parentBlockedApps.isNotEmpty()

    ParentScreen(
        symbol = Icons.Rounded.Security,
        title = stringResource(R.string.tab_protection),
        subtitle = stringResource(R.string.layers_active, activeLayers),
        isBusy = false,
        onReload = { model.refresh() }
    ) {
        // Dashboard.
        SectionCard {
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
        }

        // Notices, without buttons or setup steps.
        if (state.revoked) {
            SectionCard {
                NoticeCard(
                    symbol = Icons.Rounded.Warning,
                    title = stringResource(R.string.warn_vpn_title),
                    message = stringResource(
                        if (state.allowOtherVPN) R.string.warn_vpn_body else R.string.warn_vpn_body_off
                    )
                )
            }
        } else if (state.paused) {
            SectionCard {
                NoticeCard(
                    symbol = Icons.Rounded.Pause,
                    title = stringResource(R.string.warn_paused_title),
                    message = stringResource(R.string.warn_paused_body),
                    tint = p.orange
                )
            }
        }

        // Controls.
        CardGroup(
            title = stringResource(R.string.own_controls),
            footer = stringResource(R.string.own_protection_footer)
        ) {
            CardToggle(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.layer_vpn),
                subtitle = when {
                    state.paused -> stringResource(R.string.vpn_toggle_sub_paused)
                    state.running -> stringResource(R.string.vpn_toggle_sub_on)
                    else -> stringResource(R.string.vpn_toggle_sub_off)
                },
                isOn = state.running,
                onChange = { want ->
                    if (want) {
                        if (state.paused) onResume() else onTurnOn()
                    } else {
                        model.parentStopFilter()
                    }
                }
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Shield,
                title = stringResource(R.string.layer_adult),
                subtitle = when {
                    !state.adultFilter -> stringResource(R.string.adult_toggle_sub_off)
                    state.running -> stringResource(R.string.adult_toggle_sub_on)
                    else -> stringResource(R.string.adult_toggle_sub_wait)
                },
                isOn = state.adultFilter,
                onChange = model::parentSetAdultFilter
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
                onChange = model::parentSetGamblingFilter
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Lock,
                title = stringResource(R.string.toggle_lock_apps),
                subtitle = stringResource(R.string.toggle_lock_sub),
                isOn = lockedOn,
                onChange = model::parentSetAppsLock,
                isEnabled = state.owner || state.appLockService || state.parentBlockedApps.isNotEmpty()
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Delete,
                title = stringResource(R.string.stop_uninstall_title),
                subtitle = if (state.owner) {
                    stringResource(R.string.stop_uninstall_sub)
                } else {
                    stringResource(R.string.stop_uninstall_needs_owner)
                },
                isOn = state.appsUninstallBlocked,
                onChange = model::setAppsUninstallBlocked,
                isEnabled = state.owner
            )
            Hairline()
            CardToggle(
                symbol = Icons.Rounded.Download,
                title = stringResource(R.string.stop_installs_title),
                subtitle = if (state.owner) {
                    stringResource(R.string.stop_installs_sub)
                } else {
                    stringResource(R.string.stop_installs_needs_owner)
                },
                isOn = state.appsInstallsBlocked,
                onChange = model::setAppsInstallsBlocked,
                isEnabled = state.owner
            )
        }
    }
}
