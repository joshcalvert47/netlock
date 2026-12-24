package com.joshc.netlock.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Error
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.joshc.netlock.R
import kotlin.math.roundToInt

// MARK: - Motion

/** Presses shrink the control slightly, so every tap feels acknowledged. */
@Composable
fun Modifier.pressable(enabled: Boolean = true, onClick: () -> Unit): Modifier {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        if (pressed) 0.975f else 1f,
        animationSpec = tween(durationMillis = 160, easing = FastOutSlowInEasing),
        label = "press"
    )
    val pressedAlpha by animateFloatAsState(
        if (pressed) 0.88f else 1f,
        animationSpec = tween(durationMillis = 160, easing = FastOutSlowInEasing),
        label = "pressAlpha"
    )
    return this
        .scale(scale)
        .alpha(pressedAlpha)
        .clickable(
            interactionSource = interaction,
            indication = null,
            enabled = enabled,
            role = Role.Button,
            onClick = onClick
        )
}

/** True when the user turned system animations off (animator scale is 0). */
@Composable
fun rememberReduceMotion(): Boolean {
    val context = androidx.compose.ui.platform.LocalContext.current
    return remember(context) {
        try {
            android.provider.Settings.Global.getFloat(
                context.contentResolver,
                android.provider.Settings.Global.ANIMATOR_DURATION_SCALE,
                1f
            ) == 0f
        } catch (_: Throwable) {
            false
        }
    }
}

/**
 * Cards fade in and rise a few dp on first appearance. The index adds a short
 * stagger so a page settles top to bottom, capped at six cards so long pages
 * never feel slow. Turned off when system animations are off.
 */
@Composable
fun Modifier.cardEntrance(index: Int = 0, key: Any? = Unit): Modifier {
    val reduceMotion = rememberReduceMotion()
    val progress = remember { Animatable(if (reduceMotion) 1f else 0f) }
    LaunchedEffect(key, reduceMotion) {
        if (reduceMotion) {
            progress.snapTo(1f)
        } else {
            progress.snapTo(0f)
            progress.animateTo(
                1f,
                tween(
                    durationMillis = 220,
                    delayMillis = minOf(index, 5) * 40,
                    easing = FastOutSlowInEasing
                )
            )
        }
    }
    return this.graphicsLayer {
        alpha = progress.value
        translationY = (1f - progress.value) * 14.dp.toPx()
    }
}

// MARK: - Backdrop

/** The soft blue wash every screen sits on. */
@Composable
fun NetlockBackdrop(content: @Composable BoxScope.() -> Unit) {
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

// MARK: - Surfaces

/** A soft panel: rounded corners, a light line and one soft shadow. */
@Composable
fun SectionCard(
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(18.dp),
    content: @Composable ColumnScope.() -> Unit
) {
    val p = palette
    val shape = RoundedCornerShape(RadiusCard)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .shadow(elevation = if (p.dark) 14.dp else 10.dp, shape = shape, ambientColor = Color.Black, spotColor = Color.Black)
            .animateContentSize(
                animationSpec = spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = 0.85f)
            )
            .background(p.card, shape)
            .border(1.dp, p.cardLine.copy(alpha = 0.6f), shape)
            .padding(contentPadding),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        content = content
    )
}

/** A titled card with an optional footer, the setup wizard's group shape. */
@Composable
fun CardGroup(
    title: String,
    footer: String? = null,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    val p = palette
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            title,
            color = p.ink,
            fontSize = 18.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 4.dp)
        )
        SectionCard {
            content()
        }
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
fun Hairline() {
    val p = palette
    Box(Modifier.fillMaxWidth().height(1.dp).background(p.hairline))
}

// MARK: - Scaffold

/** The bar every tab wears: icon tile, title, subtitle and a refresh control. */
@Composable
fun TopBar(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    onReload: () -> Unit,
    isBusy: Boolean,
    tint: Color = palette.accent
) {
    val p = palette
    val bounce = remember { Animatable(1f) }
    LaunchedEffect(title) {
        bounce.snapTo(0.78f)
        bounce.animateTo(
            1f,
            spring(dampingRatio = 0.38f, stiffness = Spring.StiffnessMediumLow)
        )
    }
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
                .scale(bounce.value)
                .background(tint.copy(alpha = 0.16f), RoundedCornerShape(RadiusSmall)),
            contentAlignment = Alignment.Center
        ) {
            Icon(symbol, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            AnimatedContent(
                targetState = title,
                transitionSpec = {
                    fadeIn(tween(200)) togetherWith fadeOut(tween(150))
                },
                label = "topTitle"
            ) { text ->
                Text(
                    text,
                    color = p.ink,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            AnimatedContent(
                targetState = subtitle,
                transitionSpec = {
                    fadeIn(tween(200)) togetherWith fadeOut(tween(150))
                },
                label = "topSubtitle"
            ) { text ->
                Text(
                    text,
                    color = p.body,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        CircleIconButton(
            symbol = stringResource(R.string.action_refresh),
            icon = Icons.Rounded.Refresh,
            isBusy = isBusy,
            onClick = onReload
        )
    }
}

/** A tab page: pinned top bar and a column of cards on the blue backdrop. */
@Composable
fun ScreenScaffold(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    onReload: () -> Unit,
    isBusy: Boolean,
    tint: Color = palette.accent,
    content: @Composable ColumnScope.() -> Unit
) {
    NetlockBackdrop {
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                TopBar(symbol, title, subtitle, onReload, isBusy, tint)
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

/**
 * Same page shape as [ScreenScaffold], but the cards are items of a lazy list,
 * so a long page only composes the cards on screen.
 */
@Composable
fun LazyScreenScaffold(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    onReload: () -> Unit,
    isBusy: Boolean,
    tint: Color = palette.accent,
    content: LazyListScope.() -> Unit
) {
    NetlockBackdrop {
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                TopBar(symbol, title, subtitle, onReload, isBusy, tint)
            }
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.TopCenter) {
                LazyColumn(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth(),
                    contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 32.dp),
                    verticalArrangement = Arrangement.spacedBy(20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    content = content
                )
            }
        }
    }
}

/** The round back control every detail page puts at the left of its bar. */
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
        Icon(
            Icons.Rounded.ArrowBack,
            contentDescription = stringResource(R.string.action_back),
            tint = p.accent,
            modifier = Modifier.size(20.dp)
        )
    }
}

/**
 * The bar every detail page wears: back control, icon tile, title, subtitle and
 * an optional refresh control. Same type sizes as [TopBar], so a pushed page
 * and a tab page look like the same app.
 */
@Composable
fun DetailTopBar(
    symbol: ImageVector,
    title: String,
    subtitle: String,
    onBack: () -> Unit,
    isBusy: Boolean = false,
    onRefresh: (() -> Unit)? = null,
    tint: Color = palette.accent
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
        BackCircle(onClick = onBack)
        Box(
            modifier = Modifier
                .size(46.dp)
                .background(tint.copy(alpha = 0.16f), RoundedCornerShape(RadiusSmall)),
            contentAlignment = Alignment.Center
        ) {
            Icon(symbol, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                title,
                color = p.ink,
                fontSize = 26.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                subtitle,
                color = p.body,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (onRefresh != null) {
            CircleIconButton(
                symbol = stringResource(R.string.action_refresh),
                icon = Icons.Rounded.Refresh,
                isBusy = isBusy,
                onClick = onRefresh
            )
        }
    }
}

/** A rounded search field with a leading icon and a clear button. */
@Composable
fun SearchField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    clearLabel: String,
    modifier: Modifier = Modifier
) {
    val p = palette
    val shape = RoundedCornerShape(RadiusMedium)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(p.card, shape)
            .border(1.dp, p.cardLine.copy(alpha = 0.6f), shape)
            .padding(start = 14.dp, end = 6.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Icon(
            Icons.Rounded.Search,
            contentDescription = null,
            tint = p.body,
            modifier = Modifier.size(18.dp)
        )
        Box(Modifier.weight(1f).padding(vertical = 10.dp)) {
            if (value.isEmpty()) {
                Text(placeholder, color = p.body.copy(alpha = 0.8f), fontSize = 15.sp)
            }
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                singleLine = true,
                textStyle = TextStyle(color = p.ink, fontSize = 15.sp),
                cursorBrush = androidx.compose.ui.graphics.SolidColor(p.accent),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (value.isNotEmpty()) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .pressable { onValueChange("") },
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    Icons.Rounded.Close,
                    contentDescription = clearLabel,
                    tint = p.body,
                    modifier = Modifier.size(18.dp)
                )
            }
        }
    }
}

// MARK: - Rows

/** A small icon in a soft square, so every row shares the same left edge. */
@Composable
fun SymbolTile(symbol: ImageVector, tint: Color = palette.accent, size: Dp = 32.dp) {
    Box(
        modifier = Modifier
            .size(size)
            .background(tint.copy(alpha = 0.14f), RoundedCornerShape(RadiusSmall)),
        contentAlignment = Alignment.Center
    ) {
        Icon(symbol, contentDescription = null, tint = tint, modifier = Modifier.size(size * 0.45f))
    }
}

/** A read-only row that reports what the system says, rather than a switch. */
@Composable
fun StatusRow(
    symbol: ImageVector,
    title: String,
    value: String,
    isOn: Boolean? = null,
    tint: Color = palette.accent
) {
    val p = palette
    val targetColor = when (isOn) {
        true -> p.accent
        false -> p.red
        null -> p.body
    }
    val valueColor by animateColorAsState(
        targetValue = targetColor,
        animationSpec = tween(durationMillis = 220, easing = FastOutSlowInEasing),
        label = "statusColor"
    )
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SymbolTile(symbol, tint)
        Text(title, color = p.ink, fontSize = 16.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        AnimatedContent(
            targetState = value,
            transitionSpec = {
                fadeIn(tween(200)) togetherWith fadeOut(tween(150))
            },
            label = "statusValue"
        ) { text ->
            Text(
                text,
                color = valueColor,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

/** A card row that opens something, with a value and a chevron on the right. */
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
            val tint by animateColorAsState(targetValue = valueTint, label = "rowValueColor")
            AnimatedContent(
                targetState = value,
                transitionSpec = {
                    fadeIn(tween(200)) togetherWith fadeOut(tween(150))
                },
                label = "rowValue"
            ) { text ->
                Text(text, color = tint, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            }
        }
        if (showsChevron) {
            Icon(
                Icons.Rounded.ChevronRight,
                contentDescription = null,
                tint = p.body.copy(alpha = 0.6f),
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

/** A switch with the same tiled icon and two-line label as the rest of the cards. */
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
            Text(
                title,
                color = if (isEnabled) p.ink else p.body,
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold
            )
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

/** A warning that needs reading, rather than a row that blends in. */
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

// MARK: - Dashboard

/** A bold section name with an optional count on the right. */
@Composable
fun SectionTitle(title: String, detail: String? = null) {
    val p = palette
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(title, color = p.ink, fontSize = 20.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        if (detail != null) {
            Text(
                detail,
                color = p.body,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier
                    .background(p.track, RoundedCornerShape(50))
                    .padding(horizontal = 10.dp, vertical = 4.dp)
            )
        }
    }
}

/** A solid tinted capsule that labels the state of a card at a glance. */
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

/** A round, tappable icon that sits beside the title. */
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
            .background(p.card.copy(alpha = if (p.dark) 0.55f else 0.72f))
            .border(1.dp, p.cardLine.copy(alpha = 0.6f), CircleShape)
            .pressable { onClick() },
        contentAlignment = Alignment.Center
    ) {
        if (isBusy) {
            CircularProgressIndicator(
                color = p.accent,
                strokeWidth = 2.dp,
                modifier = Modifier.size(18.dp)
            )
        } else {
            Icon(icon, contentDescription = symbol, tint = p.accent, modifier = Modifier.size(18.dp))
        }
    }
}

/** A half-width card: icon badge, bold title and a capsule reading the state. */
@Composable
fun LayerTile(
    symbol: ImageVector,
    title: String,
    status: String,
    isOn: Boolean,
    modifier: Modifier = Modifier
) {
    val p = palette
    val tint = if (isOn) p.accent else p.orange
    SectionCard(
        modifier = modifier,
        contentPadding = PaddingValues(14.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .background(tint.copy(alpha = 0.16f), RoundedCornerShape(RadiusSmall)),
                contentAlignment = Alignment.Center
            ) {
                Icon(symbol, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
            }
            Icon(
                if (isOn) Icons.Rounded.CheckCircle else Icons.Rounded.Error,
                contentDescription = null,
                tint = tint,
                modifier = Modifier.size(19.dp)
            )
        }
        Text(
            title,
            color = p.ink,
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            lineHeight = 19.sp,
            modifier = Modifier.padding(top = 10.dp)
        )
        Spacer(Modifier.height(4.dp))
        Text(
            status,
            color = tint,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .background(tint.copy(alpha = 0.14f), RoundedCornerShape(50))
                .padding(vertical = 6.dp, horizontal = 10.dp)
        )
    }
}

/** A quiet line that fills the gap when a list has nothing in it. */
@Composable
fun EmptyLine(text: String, modifier: Modifier = Modifier) {
    val p = palette
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(p.track.copy(alpha = 0.5f), RoundedCornerShape(RadiusSmall))
            .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        SymbolTile(Icons.Rounded.Info, tint = p.body)
        Text(text, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
    }
}

// MARK: - Score

@Composable
fun scoreColor(score: Int): Color {
    val p = palette
    return when {
        score >= 85 -> p.accent
        score >= 45 -> p.orange
        else -> p.red
    }
}

@Composable
fun ScoreRing(score: Int, modifier: Modifier = Modifier) {
    val p = palette
    val color = scoreColor(score)
    val animated by animateFloatAsState(
        targetValue = score.toFloat(),
        animationSpec = spring(dampingRatio = 0.86f, stiffness = 90f),
        label = "score"
    )
    val sweep = animated.coerceIn(0f, 100f) / 100f * 360f
    Box(modifier.size(112.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val stroke = 13.dp.toPx()
            val inset = stroke / 2f
            val arcSize = Size(size.width - stroke, size.height - stroke)
            drawArc(
                color = p.track,
                startAngle = 0f,
                sweepAngle = 360f,
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = Stroke(stroke)
            )
            if (sweep > 0f) {
                rotate(-90f) {
                    drawArc(
                        brush = Brush.sweepGradient(
                            listOf(color.copy(alpha = 0.6f), color, color.copy(alpha = 0.6f)),
                            center = center
                        ),
                        startAngle = 0f,
                        sweepAngle = sweep,
                        useCenter = false,
                        topLeft = Offset(inset, inset),
                        size = arcSize,
                        style = Stroke(stroke, cap = StrokeCap.Round)
                    )
                }
            }
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("${animated.roundToInt()}", color = p.ink, fontSize = 34.sp, fontWeight = FontWeight.Bold)
            Text("of 100", color = p.body, fontSize = 11.sp, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
fun ScoreProgressBar(value: Int, modifier: Modifier = Modifier) {
    val p = palette
    val color = scoreColor(value)
    val fraction by animateFloatAsState(
        targetValue = value.coerceIn(0, 100) / 100f,
        animationSpec = spring(dampingRatio = 0.86f, stiffness = 120f),
        label = "bar"
    )
    Box(
        modifier
            .fillMaxWidth()
            .height(10.dp)
            .background(p.track, RoundedCornerShape(50))
    ) {
        Box(
            Modifier
                .fillMaxWidth(fraction)
                .height(10.dp)
                .background(color, RoundedCornerShape(50))
        )
    }
}

// MARK: - Mascot

enum class MascotMood { HAPPY, CALM, WORRIED }

/** The setup companion: a soft gradient face that reacts to the score. */
@Composable
fun MascotFace(mood: MascotMood = MascotMood.HAPPY, size: Dp = 40.dp) {
    val p = palette
    val colors = when (mood) {
        MascotMood.HAPPY -> listOf(Color(0xFFB8D9FF), Color(0xFF4D8CFA))
        MascotMood.CALM -> listOf(Color(0xFFA8CCFF), Color(0xFF3D7AF0))
        MascotMood.WORRIED -> listOf(Color(0xFF99BDFA), Color(0xFF2E66DB))
    }
    val mouthDepth = when (mood) {
        MascotMood.HAPPY -> 1f
        MascotMood.CALM -> 0.55f
        MascotMood.WORRIED -> -0.45f
    }
    val phase = rememberInfiniteTransition(label = "breathing")
    val breathing by phase.animateFloat(
        initialValue = 0.98f,
        targetValue = 1.03f,
        animationSpec = infiniteRepeatable(
            animation = tween(2400, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "breathe"
    )
    val ink = Color(0xFF0D173D)
    val sizePx = with(androidx.compose.ui.platform.LocalDensity.current) { size.toPx() }

    Box(
        modifier = Modifier
            .size(size)
            .scale(breathing)
            .clip(RoundedCornerShape(size / 2))
            .background(Brush.linearGradient(colors, start = Offset.Zero, end = Offset(sizePx, sizePx)))
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val w = this.size.width
            val h = this.size.height
            val eyeStroke = w * 0.07f
            val mouthStroke = w * 0.08f
            fun arc(x: Float, y: Float, aw: Float, ah: Float, depth: Float): Path {
                val path = Path()
                path.moveTo(x, y)
                path.quadraticBezierTo(x + aw / 2f, y + ah * 2f * depth, x + aw, y)
                return path
            }
            val eyeW = w * 0.19f
            val eyeH = w * 0.08f
            val eyeY = h * 0.5f - w * 0.09f - eyeH / 2f
            val gap = w * 0.17f
            val eyeStartLeft = w / 2f - gap / 2f - eyeW
            val eyeStartRight = w / 2f + gap / 2f
            drawPath(arc(eyeStartLeft, eyeY, eyeW, eyeH, 0.9f), ink, style = Stroke(eyeStroke, cap = StrokeCap.Round))
            drawPath(arc(eyeStartRight, eyeY, eyeW, eyeH, 0.9f), ink, style = Stroke(eyeStroke, cap = StrokeCap.Round))

            val mouthW = w * 0.42f
            val mouthH = w * 0.18f
            val mouthX = w / 2f - mouthW / 2f
            val mouthY = h * 0.5f + w * 0.13f - mouthH / 2f
            drawPath(
                arc(mouthX, mouthY, mouthW, mouthH, mouthDepth),
                ink,
                style = Stroke(mouthStroke, cap = StrokeCap.Round)
            )
        }
    }
}

// MARK: - Buttons

/** The primary action: a soft accent capsule; the secondary one: a tinted capsule. */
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
    val scale by animateFloatAsState(
        if (pressed) 0.97f else 1f,
        animationSpec = tween(durationMillis = 160, easing = FastOutSlowInEasing),
        label = "button"
    )
    val pressAlpha by animateFloatAsState(
        if (pressed) 0.92f else 1f,
        animationSpec = tween(durationMillis = 160, easing = FastOutSlowInEasing),
        label = "buttonAlpha"
    )
    val shape = RoundedCornerShape(50)
    val fill: Brush = if (prominent) {
        Brush.verticalGradient(listOf(lerp(p.accent, Color.White, 0.14f), p.accent))
    } else {
        Brush.verticalGradient(listOf(p.accent.copy(alpha = 0.18f), p.accent.copy(alpha = 0.12f)))
    }
    val foreground = if (prominent) Color.White else p.accent
    val contentColor by animateColorAsState(
        targetValue = if (enabled) foreground else foreground.copy(alpha = 0.45f),
        label = "buttonColor"
    )

    Row(
        modifier = modifier
            .then(if (fillWidth) Modifier.fillMaxWidth() else Modifier)
            .alpha(if (enabled) pressAlpha else pressAlpha * 0.45f)
            .scale(scale)
            .shadow(elevation = if (enabled) 6.dp else 0.dp, shape = shape, ambientColor = Color.Black, spotColor = Color.Black)
            .clip(shape)
            .background(fill, shape)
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
                color = contentColor,
                strokeWidth = 2.dp
            )
            Spacer(Modifier.width(8.dp))
        } else if (icon != null) {
            Icon(icon, contentDescription = null, tint = contentColor, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
        }
        Text(text, color = contentColor, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** The finished-setup moment, rather than a plain row of checkmarks. */
@Composable
fun CompletionBadge() {
    val p = palette
    var appeared by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { appeared = true }
    val fillScale by animateFloatAsState(
        targetValue = if (appeared) 1f else 0.7f,
        animationSpec = spring(dampingRatio = 0.62f, stiffness = 160f),
        label = "badgeFill"
    )
    val ringScale by animateFloatAsState(
        targetValue = if (appeared) 1f else 0.85f,
        animationSpec = spring(dampingRatio = 0.62f, stiffness = 160f),
        label = "badgeRing"
    )
    val iconScale by animateFloatAsState(
        targetValue = if (appeared) 1f else 0.5f,
        animationSpec = spring(dampingRatio = 0.55f, stiffness = 180f),
        label = "badgeIcon"
    )
    val alpha by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = tween(durationMillis = 220),
        label = "badgeAlpha"
    )
    Box(contentAlignment = Alignment.Center, modifier = Modifier.size(112.dp).alpha(alpha)) {
        Box(
            Modifier
                .size(112.dp)
                .scale(fillScale)
                .background(p.accent.copy(alpha = 0.12f), CircleShape)
        )
        Box(
            Modifier
                .size(112.dp)
                .scale(ringScale)
                .border(1.dp, p.accent.copy(alpha = 0.25f), CircleShape)
        )
        Icon(
            Icons.Rounded.CheckCircle,
            contentDescription = "Setup complete",
            tint = p.accent,
            modifier = Modifier
                .size(40.dp)
                .scale(iconScale)
        )
    }
}

/** A light band that travels across a bar, like the iOS step shimmer. */
@Composable
fun ShimmerOverlay(modifier: Modifier = Modifier) {
    val transition = rememberInfiniteTransition(label = "shimmer")
    val travel by transition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 2400, easing = LinearEasing),
            repeatMode = RepeatMode.Restart
        ),
        label = "shimmerTravel"
    )
    Box(
        modifier.drawBehind {
            val bandWidth = size.width * 0.55f
            val left = (size.width + bandWidth) * travel - bandWidth
            drawRect(
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.Transparent,
                        Color.White.copy(alpha = 0.55f),
                        Color.Transparent
                    ),
                    start = Offset(left, 0f),
                    end = Offset(left + bandWidth, 0f)
                ),
                topLeft = Offset(left, 0f),
                size = Size(bandWidth, size.height)
            )
        }
    )
}
