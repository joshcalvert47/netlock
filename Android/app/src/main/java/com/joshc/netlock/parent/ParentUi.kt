package com.joshc.netlock.parent

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.NotificationsNone
import androidx.compose.material.icons.outlined.People
import androidx.compose.material.icons.outlined.Security
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.People
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Settings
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.joshc.netlock.R
import com.joshc.netlock.ui.CircleIconButton
import com.joshc.netlock.ui.RadiusSmall
import com.joshc.netlock.ui.palette
import com.joshc.netlock.ui.pressable
import com.joshc.netlock.ui.rememberHaptics

/**
 * Fades and lifts a card into place the first time it appears. [key] scopes
 * the animation to the screen or child, so later recompositions do not replay
 * it. The stagger is capped so long pages still settle quickly.
 */
@Composable
fun StaggeredEntrance(key: Any?, index: Int, content: @Composable () -> Unit) {
    var shown by remember(key) { mutableStateOf(false) }
    val delayMs = index.coerceIn(0, 6) * 40
    val alpha by animateFloatAsState(
        targetValue = if (shown) 1f else 0f,
        animationSpec = tween(durationMillis = 220, delayMillis = delayMs, easing = FastOutSlowInEasing),
        label = "entranceAlpha"
    )
    val lift by animateDpAsState(
        targetValue = if (shown) 0.dp else 10.dp,
        animationSpec = tween(durationMillis = 220, delayMillis = delayMs, easing = FastOutSlowInEasing),
        label = "entranceLift"
    )
    LaunchedEffect(key) { shown = true }
    Box(
        Modifier
            .fillMaxWidth()
            .graphicsLayer {
                this.alpha = alpha
                translationY = lift.toPx()
            }
    ) {
        content()
    }
}

@Composable
fun ParentBackdrop(content: @Composable BoxScope.() -> Unit) {
    val p = palette
    Box(Modifier.fillMaxSize().background(p.background)) {
        Box(
            Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        listOf(p.backgroundTop, p.accentSoft.copy(alpha = 0.45f))
                    )
                )
        )
        content()
    }
}

@Composable
fun ParentDivider() {
    val p = palette
    Box(Modifier.fillMaxWidth().height(1.dp).background(p.hairline))
}

@Composable
fun ParentTopBar(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    isBusy: Boolean,
    onReload: () -> Unit
) {
    val p = palette
    Row(
        modifier = Modifier
            .widthIn(max = 560.dp)
            .fillMaxWidth()
            .padding(horizontal = 20.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(
            modifier = Modifier
                .size(46.dp)
                .background(p.accent.copy(alpha = 0.16f), androidx.compose.foundation.shape.RoundedCornerShape(RadiusSmall)),
            contentAlignment = Alignment.Center
        ) {
            Icon(symbol, contentDescription = null, tint = p.accent, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, color = p.ink, fontSize = 25.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        CircleIconButton(stringResource(R.string.action_refresh), Icons.Rounded.Refresh, isBusy = isBusy, onClick = onReload)
    }
}

@Composable
fun ParentScreen(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    isBusy: Boolean,
    onReload: () -> Unit,
    content: @Composable ColumnScope.() -> Unit
) {
    ParentBackdrop {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                ParentTopBar(symbol, title, subtitle, isBusy, onReload)
            }
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.TopCenter) {
                Column(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 20.dp)
                        .padding(top = 16.dp, bottom = 32.dp),
                    verticalArrangement = Arrangement.spacedBy(20.dp),
                    content = content
                )
            }
        }
    }
}

@Composable
fun ParentDetailScreen(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    isBusy: Boolean,
    onBack: () -> Unit,
    onReload: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    val p = palette
    ParentBackdrop {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                Row(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    BackCircle(onClick = onBack)
                    Box(
                        modifier = Modifier
                            .size(46.dp)
                            .background(p.accent.copy(alpha = 0.16f), androidx.compose.foundation.shape.RoundedCornerShape(RadiusSmall)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(symbol, contentDescription = null, tint = p.accent, modifier = Modifier.size(22.dp))
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(title, color = p.ink, fontSize = 23.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(subtitle, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (onReload != null) {
                        CircleIconButton(stringResource(R.string.action_refresh), Icons.Rounded.Refresh, isBusy = isBusy, onClick = onReload)
                    }
                }
            }
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.TopCenter) {
                Column(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 20.dp)
                        .padding(top = 16.dp, bottom = 32.dp),
                    verticalArrangement = Arrangement.spacedBy(20.dp),
                    content = content
                )
            }
        }
    }
}

enum class ParentTab(val titleRes: Int, val filled: ImageVector, val outline: ImageVector) {
    CHILDREN(R.string.parent_tab_children, Icons.Rounded.People, Icons.Outlined.People),
    ALERTS(R.string.parent_tab_alerts, Icons.Rounded.Notifications, Icons.Outlined.NotificationsNone),
    PROTECTION(R.string.tab_protection, Icons.Rounded.Security, Icons.Outlined.Security),
    SETTINGS(R.string.tab_settings, Icons.Rounded.Settings, Icons.Outlined.Settings)
}

@Composable
fun ParentTabBar(
    current: ParentTab,
    hasAlerts: Boolean,
    showProtection: Boolean = false,
    onSelect: (ParentTab) -> Unit
) {
    val p = palette
    val haptics = rememberHaptics()
    Column(Modifier.fillMaxWidth().background(p.card)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(p.cardLine))
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 8.dp)
        ) {
            ParentTab.entries.filter { it != ParentTab.PROTECTION || showProtection }.forEach { item ->
                val selected = item == current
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
                                onSelect(item)
                            }
                        }
                        .padding(vertical = 6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Box {
                        Icon(
                            imageVector = if (selected) item.filled else item.outline,
                            contentDescription = null,
                            tint = tint,
                            modifier = Modifier.size(21.dp)
                        )
                        if (item == ParentTab.ALERTS && hasAlerts) {
                            Box(
                                Modifier
                                    .align(Alignment.TopEnd)
                                    .offset(x = 5.dp, y = (-3).dp)
                                    .size(8.dp)
                                    .background(p.red, CircleShape)
                            )
                        }
                    }
                    Text(stringResource(item.titleRes), color = tint, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                }
            }
        }
    }
}

@Composable
fun BackCircle(onClick: () -> Unit) {
    val p = palette
    Box(
        modifier = Modifier
            .size(44.dp)
            .clip(CircleShape)
            .background(p.card.copy(alpha = if (p.dark) 0.55f else 0.72f))
            .border(1.dp, p.cardLine.copy(alpha = 0.6f), CircleShape)
            .pressable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Icon(Icons.Rounded.ArrowBack, contentDescription = stringResource(R.string.action_back), tint = p.accent, modifier = Modifier.size(20.dp))
    }
}

@Composable
fun CheckCircle(tint: Color = palette.accent) {
    Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
}
