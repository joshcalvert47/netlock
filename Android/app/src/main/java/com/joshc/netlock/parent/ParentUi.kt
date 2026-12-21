package com.joshc.netlock.parent

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.NotificationsNone
import androidx.compose.material.icons.outlined.People
import androidx.compose.material.icons.outlined.Security
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.People
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Immutable
data class Palette(
    val dark: Boolean,
    val accent: Color,
    val accentSoft: Color,
    val orange: Color,
    val red: Color,
    val ink: Color,
    val body: Color,
    val hairline: Color,
    val track: Color,
    val surface: Color,
    val card: Color,
    val cardLine: Color,
    val cardEdge: Color,
    val background: Color,
    val backgroundTop: Color
)

private val LightPalette = Palette(
    dark = false,
    accent = Color(0xFF2666EB),
    accentSoft = Color(0xFF99C2FF),
    orange = Color(0xFFFF9500),
    red = Color(0xFFFF3B30),
    ink = Color(0xFF14161C),
    body = Color(0xFF5A6272),
    hairline = Color(0x1414161C),
    track = Color(0x1A14161C),
    surface = Color(0xFFF1F2F6),
    card = Color(0xFFFFFFFF),
    cardLine = Color(0xFFD6E0F5),
    cardEdge = Color(0xFFCCD9F0),
    background = Color(0xFFE6F0FF),
    backgroundTop = Color(0xFFEDF5FF)
)

private val DarkPalette = Palette(
    dark = true,
    accent = Color(0xFF6BA8FF),
    accentSoft = Color(0xFF99C2FF),
    orange = Color(0xFFFF9F0A),
    red = Color(0xFFFF453A),
    ink = Color(0xFFF2F4FA),
    body = Color(0xFFA6AFC2),
    hairline = Color(0x1FFFFFFF),
    track = Color(0x1AFFFFFF),
    surface = Color(0xFF1E2433),
    card = Color(0xFF171F45),
    cardLine = Color(0x1FFFFFFF),
    cardEdge = Color(0xFF0D142E),
    background = Color(0xFF080F2B),
    backgroundTop = Color(0xFF121F4D)
)

val LocalPalette = staticCompositionLocalOf { LightPalette }

val palette: Palette
    @Composable get() = LocalPalette.current

@Composable
fun ParentTheme(content: @Composable () -> Unit) {
    val p = if (isSystemInDarkTheme()) DarkPalette else LightPalette
    val colors = if (p.dark) {
        darkColorScheme(
            primary = p.accent,
            onPrimary = Color.White,
            primaryContainer = p.accent.copy(alpha = 0.22f),
            onPrimaryContainer = p.ink,
            secondary = p.body,
            onSecondary = Color.White,
            background = p.background,
            onBackground = p.ink,
            surface = p.card,
            onSurface = p.ink,
            surfaceVariant = p.surface,
            onSurfaceVariant = p.body,
            error = p.red,
            onError = Color.White,
            outline = p.cardLine
        )
    } else {
        lightColorScheme(
            primary = p.accent,
            onPrimary = Color.White,
            primaryContainer = p.accent.copy(alpha = 0.14f),
            onPrimaryContainer = p.ink,
            secondary = p.body,
            onSecondary = Color.White,
            background = p.background,
            onBackground = p.ink,
            surface = p.card,
            onSurface = p.ink,
            surfaceVariant = p.surface,
            onSurfaceVariant = p.body,
            error = p.red,
            onError = Color.White,
            outline = p.cardLine
        )
    }
    CompositionLocalProvider(LocalPalette provides p) {
        MaterialTheme(colorScheme = colors, content = content)
    }
}

@Composable
fun rememberHaptics(): Haptics {
    val feedback = LocalHapticFeedback.current
    return remember(feedback) { Haptics(feedback) }
}

class Haptics(private val feedback: androidx.compose.ui.hapticfeedback.HapticFeedback) {
    fun selection() {
        feedback.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }
}

@Composable
fun Modifier.pressable(enabled: Boolean = true, onClick: () -> Unit): Modifier {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by androidx.compose.animation.core.animateFloatAsState(
        if (pressed) 0.97f else 1f,
        animationSpec = tween(durationMillis = 180, easing = FastOutSlowInEasing),
        label = "press"
    )
    val pressedAlpha by androidx.compose.animation.core.animateFloatAsState(
        if (pressed) 0.85f else 1f,
        animationSpec = tween(durationMillis = 180, easing = FastOutSlowInEasing),
        label = "pressAlpha"
    )
    return this
        .scale(scale)
        .alpha(pressedAlpha)
        .clickable(
            interactionSource = interaction,
            indication = null,
            enabled = enabled,
            onClick = onClick
        )
}

/**
 * Fades and lifts a card into place the first time it appears. [key] scopes
 * the animation to the screen or child, so later recompositions do not replay
 * it. The stagger is capped so long pages still settle quickly.
 */
@Composable
fun StaggeredEntrance(key: Any?, index: Int, content: @Composable () -> Unit) {
    var shown by remember(key) { mutableStateOf(false) }
    val delayMs = index.coerceIn(0, 6) * 45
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
fun SectionCard(
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(16.dp),
    content: @Composable ColumnScope.() -> Unit
) {
    val p = palette
    val shape = RoundedCornerShape(16.dp)
    Box(modifier.fillMaxWidth().padding(bottom = 3.dp)) {
        Box(
            Modifier
                .matchParentSize()
                .offset(y = 3.dp)
                .background(p.cardEdge, shape)
        )
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(p.card, shape)
                .border(2.dp, p.cardLine, shape)
                .padding(contentPadding),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            content = content
        )
    }
}

@Composable
fun CardGroup(
    title: String,
    footer: String? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    val p = palette
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            title,
            color = p.ink,
            fontSize = 18.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 4.dp)
        )
        SectionCard { content() }
        if (footer != null) {
            Text(
                footer,
                color = p.body,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
        }
    }
}

@Composable
fun ParentDivider() {
    val p = palette
    Box(Modifier.fillMaxWidth().height(1.dp).background(p.hairline))
}

@Composable
fun CircleIconButton(
    symbol: String,
    icon: ImageVector,
    isBusy: Boolean = false,
    onClick: () -> Unit
) {
    val p = palette
    Box(
        modifier = Modifier
            .size(44.dp)
            .clip(CircleShape)
            .background(p.card)
            .border(1.dp, p.cardLine, CircleShape)
            .pressable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        if (isBusy) {
            CircularProgressIndicator(color = p.accent, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
        } else {
            Icon(icon, contentDescription = symbol, tint = p.accent, modifier = Modifier.size(18.dp))
        }
    }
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
                .background(p.accent.copy(alpha = 0.16f), RoundedCornerShape(15.dp)),
            contentAlignment = Alignment.Center
        ) {
            Icon(symbol, contentDescription = null, tint = p.accent, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, color = p.ink, fontSize = 25.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        CircleIconButton("Refresh", Icons.Rounded.Refresh, isBusy = isBusy, onClick = onReload)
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
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .background(p.card)
                            .border(1.dp, p.cardLine, CircleShape)
                            .pressable { onBack() },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(Icons.Rounded.ArrowBack, contentDescription = "Back", tint = p.accent, modifier = Modifier.size(20.dp))
                    }
                    Box(
                        modifier = Modifier
                            .size(46.dp)
                            .background(p.accent.copy(alpha = 0.16f), RoundedCornerShape(15.dp)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(symbol, contentDescription = null, tint = p.accent, modifier = Modifier.size(22.dp))
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(title, color = p.ink, fontSize = 23.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(subtitle, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (onReload != null) {
                        CircleIconButton("Refresh", Icons.Rounded.Refresh, isBusy = isBusy, onClick = onReload)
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

@Composable
fun SymbolTile(symbol: ImageVector, tint: Color = palette.accent, size: Dp = 32.dp) {
    Box(
        modifier = Modifier
            .size(size)
            .background(tint.copy(alpha = 0.14f), RoundedCornerShape(10.dp)),
        contentAlignment = Alignment.Center
    ) {
        Icon(symbol, contentDescription = null, tint = tint, modifier = Modifier.size(size * 0.45f))
    }
}

@Composable
fun StatusRow(
    symbol: ImageVector,
    title: String,
    value: String,
    isOn: Boolean? = null,
    tint: Color = palette.accent
) {
    val p = palette
    val valueColor = when (isOn) {
        true -> p.accent
        false -> p.red
        null -> p.body
    }
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(symbol, tint)
        Text(title, color = p.ink, fontSize = 16.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Text(value, color = valueColor, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun CardRow(
    symbol: ImageVector,
    title: String,
    value: String? = null,
    valueTint: Color = palette.body,
    tint: Color = palette.accent,
    showsChevron: Boolean = true,
    onClick: (() -> Unit)? = null
) {
    val p = palette
    val rowModifier = if (onClick != null) {
        Modifier.fillMaxWidth().pressable { onClick() }
    } else {
        Modifier.fillMaxWidth()
    }
    Row(
        modifier = rowModifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(symbol, tint)
        Text(title, color = p.ink, fontSize = 16.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        if (value != null) {
            Text(value, color = valueTint, fontSize = 15.sp, fontWeight = FontWeight.Bold)
        }
        if (showsChevron) {
            Icon(Icons.Rounded.ChevronRight, contentDescription = null, tint = p.body.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun CardToggle(
    symbol: ImageVector,
    title: String,
    isOn: Boolean,
    onChange: (Boolean) -> Unit,
    subtitle: String? = null,
    isEnabled: Boolean = true,
    tint: Color = palette.accent
) {
    val p = palette
    val haptics = rememberHaptics()
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(symbol, tint.copy(alpha = if (isEnabled) 1f else 0.4f))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, color = if (isEnabled) p.ink else p.body, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            if (subtitle != null) {
                Text(subtitle, color = p.body, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        Switch(
            checked = isOn,
            onCheckedChange = { next ->
                haptics.selection()
                onChange(next)
            },
            enabled = isEnabled,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = p.accent,
                uncheckedThumbColor = Color.White,
                uncheckedTrackColor = p.track.copy(alpha = 0.25f),
                uncheckedBorderColor = p.hairline,
                disabledCheckedTrackColor = p.accent.copy(alpha = 0.4f),
                disabledUncheckedTrackColor = p.track
            )
        )
    }
}

@Composable
fun NoticeCard(
    symbol: ImageVector,
    title: String,
    message: String,
    tint: Color = palette.orange
) {
    val p = palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(symbol, tint)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(title, color = p.ink, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            Text(message, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
fun StatusBadge(text: String, tint: Color = palette.accent) {
    Text(
        text.uppercase(),
        color = tint,
        fontSize = 12.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = 0.6.sp,
        modifier = Modifier
            .background(tint.copy(alpha = 0.14f), RoundedCornerShape(50))
            .padding(horizontal = 10.dp, vertical = 5.dp)
    )
}

@Composable
fun GlassButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    prominent: Boolean = true,
    enabled: Boolean = true,
    icon: ImageVector? = null,
    fillWidth: Boolean = true,
    busy: Boolean = false
) {
    val p = palette
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by androidx.compose.animation.core.animateFloatAsState(
        if (pressed) 0.98f else 1f,
        animationSpec = tween(durationMillis = 120, easing = FastOutSlowInEasing),
        label = "button"
    )
    val shape = RoundedCornerShape(16.dp)
    val background = if (prominent) p.accent else p.surface
    val foreground = if (prominent) Color.White else p.ink
    Row(
        modifier = modifier
            .then(if (fillWidth) Modifier.fillMaxWidth() else Modifier)
            .scale(scale)
            .clip(shape)
            .background(if (enabled) background else background.copy(alpha = 0.45f), shape)
            .then(if (prominent) Modifier else Modifier.border(1.dp, p.hairline, shape))
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = enabled && !busy,
                onClick = onClick
            )
            .defaultMinSize(minHeight = 50.dp)
            .padding(horizontal = 18.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (busy) {
            CircularProgressIndicator(
                modifier = Modifier.size(18.dp),
                color = foreground,
                strokeWidth = 2.dp
            )
            Spacer(Modifier.width(8.dp))
        } else if (icon != null) {
            Icon(icon, contentDescription = null, tint = foreground, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
        }
        Text(text, color = foreground, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

enum class ParentTab(val title: String, val filled: ImageVector, val outline: ImageVector) {
    CHILDREN("Children", Icons.Rounded.People, Icons.Outlined.People),
    ALERTS("Alerts", Icons.Rounded.Notifications, Icons.Outlined.NotificationsNone),
    PROTECTION("Protection", Icons.Rounded.Security, Icons.Outlined.Security),
    SETTINGS("Settings", Icons.Rounded.Settings, Icons.Outlined.Settings)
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
                    Text(item.title, color = tint, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1)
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
            .background(p.card)
            .border(1.dp, p.cardLine, CircleShape)
            .pressable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        Icon(Icons.Rounded.ArrowBack, contentDescription = "Back", tint = p.accent, modifier = Modifier.size(20.dp))
    }
}

@Composable
fun CheckCircle(tint: Color = palette.accent) {
    Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
}
