package com.joshc.netlock.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Backspace
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.activity.compose.BackHandler
import com.joshc.netlock.R
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.vm.MainViewModel
import kotlinx.coroutines.delay

/** The passcode screen: prompt and dots above, a large keypad below. */
@Composable
fun PinDialogScreen(
    dialog: MainViewModel.PinDialog,
    canRecover: Boolean,
    canAskParent: Boolean,
    onDismiss: () -> Unit,
    onSubmit: (String) -> Unit,
    onSubmitRecovery: (String) -> Unit,
    onStartRecovery: () -> Unit,
    onAskParent: () -> Unit
) {
    val p = palette
    val recovery = dialog.mode == MainViewModel.PinMode.RECOVER
    val creating = dialog.mode == MainViewModel.PinMode.CREATE ||
        dialog.mode == MainViewModel.PinMode.CONFIRM
    val length = PinStore.MAX_LENGTH
    var digits by remember(dialog.mode, dialog.title) { mutableStateOf("") }
    var submitted by remember(dialog.mode, dialog.title) { mutableStateOf(false) }
    var pendingSubmit by remember(dialog.mode, dialog.title) { mutableStateOf<String?>(null) }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    val haptics = rememberHaptics()
    val shake = remember { Animatable(0f) }

    LaunchedEffect(dialog.lockedUntil) {
        while (dialog.lockedUntil > System.currentTimeMillis()) {
            now = System.currentTimeMillis()
            delay(1_000)
        }
        now = System.currentTimeMillis()
    }

    val locked = dialog.lockedUntil > now
    val shownError = if (dialog.lockedUntil > 0 && !locked) null else dialog.error

    // Keep the sixth dot on screen for a moment so a correct PIN does not
    // close the screen before the last digit is seen.
    LaunchedEffect(pendingSubmit) {
        val entered = pendingSubmit ?: return@LaunchedEffect
        delay(90)
        pendingSubmit = null
        digits = ""
        if (recovery) onSubmitRecovery(entered) else onSubmit(entered)
    }
    val latestError by rememberUpdatedState(shownError)
    val latestSubmitted by rememberUpdatedState(submitted)

    // The same three feedback moments as the iOS PIN screen: a tick per digit,
    // a rejection tap with a shake for a wrong PIN, and a success tap when the
    // screen closes after a correct one.
    LaunchedEffect(dialog.error, locked) {
        if (dialog.error != null && !locked) {
            haptics.error()
            shake.snapTo(0f)
            shake.animateTo(1f, tween(durationMillis = 400, easing = LinearEasing))
        }
    }
    DisposableEffect(Unit) {
        onDispose {
            if (latestSubmitted && latestError == null) haptics.success()
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        val blocker = remember { MutableInteractionSource() }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .zIndex(2f)
                .clickable(interactionSource = blocker, indication = null) {}
        ) {
            NetlockBackdrop {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .statusBarsPadding()
                        .navigationBarsPadding()
                        .padding(horizontal = 24.dp),
                    contentAlignment = Alignment.Center
                ) {
                    // The prompt and the keypad are one centered block. On a
                    // short screen the block scrolls instead of being cut off.
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState())
                            .padding(vertical = 16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Text(
                            stringResource(if (recovery) R.string.recovery_dialog_title else R.string.pin_label)
                                .uppercase(),
                            color = p.body.copy(alpha = 0.7f),
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = 0.9.sp
                        )
                        Icon(
                            imageVector = if (creating || recovery) Icons.Rounded.Person else Icons.Rounded.Lock,
                            contentDescription = null,
                            tint = if (creating || recovery) p.accent else p.body,
                            modifier = Modifier.size(32.dp)
                        )
                        Text(
                            dialog.title,
                            color = p.ink,
                            fontSize = 19.sp,
                            lineHeight = 24.sp,
                            fontWeight = FontWeight.SemiBold,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.widthIn(max = 360.dp)
                        )
                        Spacer(Modifier.height(2.dp))
                        PinDots(
                            count = digits.length,
                            length = length,
                            modifier = Modifier.graphicsLayer {
                                translationX = kotlin.math.sin(shake.value * Math.PI * 3).toFloat() * 8.dp.toPx()
                            }
                        )
                        Text(
                            shownError ?: stringResource(captionFor(dialog.mode)),
                            color = if (shownError != null) p.red else p.body,
                            fontSize = 13.sp,
                            lineHeight = 18.sp,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.widthIn(max = 340.dp)
                        )
                        if (!recovery && canRecover && dialog.mode == MainViewModel.PinMode.VERIFY && !locked) {
                            Text(
                                stringResource(R.string.recovery_use),
                                color = p.accent,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier
                                    .pressable { onStartRecovery() }
                                    .padding(horizontal = 12.dp, vertical = 8.dp)
                            )
                        }
                        if (!recovery && canAskParent && dialog.mode == MainViewModel.PinMode.VERIFY && !locked) {
                            Text(
                                stringResource(R.string.ask_parent),
                                color = p.accent,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier
                                    .pressable { onAskParent() }
                                    .padding(horizontal = 12.dp, vertical = 8.dp)
                            )
                        }

                        Spacer(Modifier.height(8.dp))

                        PinPad(
                            isEnabled = !locked && pendingSubmit == null,
                            onDigit = { digit ->
                                if (digits.length < length && pendingSubmit == null) {
                                    haptics.selection()
                                    digits += digit.toString()
                                    if (digits.length == length) {
                                        submitted = true
                                        pendingSubmit = digits
                                    }
                                }
                            },
                            onDelete = { digits = digits.dropLast(1) },
                            onCancel = onDismiss
                        )
                    }
                }
            }
        }
    }
}

private fun captionFor(mode: MainViewModel.PinMode): Int = when (mode) {
    MainViewModel.PinMode.CREATE -> R.string.pin_create_caption
    MainViewModel.PinMode.CONFIRM -> R.string.pin_confirm_caption
    MainViewModel.PinMode.RECOVER -> R.string.recovery_code_title
    MainViewModel.PinMode.VERIFY -> R.string.pin_caption
}

@Composable
private fun PinDots(count: Int, length: Int, modifier: Modifier = Modifier) {
    val p = palette
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
        repeat(length) { index ->
            val fill by animateFloatAsState(
                targetValue = if (index < count) 1f else 0f,
                animationSpec = tween(durationMillis = 120, easing = FastOutSlowInEasing),
                label = "dot"
            )
            Box(
                modifier = Modifier
                    .size(15.dp)
                    .border(1.5.dp, p.body.copy(alpha = 0.4f), CircleShape),
                contentAlignment = Alignment.Center
            ) {
                Box(
                    modifier = Modifier
                        .size(15.dp)
                        .scale(0.6f + 0.4f * fill)
                        .alpha(fill)
                        .background(p.ink, CircleShape)
                )
            }
        }
    }
}

@Composable
private fun PinPad(
    isEnabled: Boolean,
    onDigit: (Int) -> Unit,
    onDelete: () -> Unit,
    onCancel: () -> Unit
) {
    val p = palette
    val letters = remember {
        mapOf(
            2 to "ABC", 3 to "DEF", 4 to "GHI", 5 to "JKL",
            6 to "MNO", 7 to "PQRS", 8 to "TUV", 9 to "WXYZ"
        )
    }
    Column(
        modifier = Modifier
            .widthIn(max = 320.dp)
            .fillMaxWidth()
            .alpha(if (isEnabled) 1f else 0.4f),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        for (start in listOf(1, 4, 7)) {
            Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                for (number in start until start + 3) {
                    PinKey(number, letters[number], isEnabled) { onDigit(number) }
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            Box(
                modifier = Modifier
                    .size(76.dp)
                    .pressable(enabled = isEnabled) { onCancel() },
                contentAlignment = Alignment.Center
            ) {
                Text(
                    stringResource(R.string.cancel),
                    color = p.ink,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    softWrap = false,
                    textAlign = TextAlign.Center
                )
            }
            PinKey(0, null, isEnabled) { onDigit(0) }
            PinKeyButton(isEnabled, onDelete) {
                Icon(
                    Icons.Rounded.Backspace,
                    contentDescription = stringResource(R.string.action_delete),
                    tint = p.ink,
                    modifier = Modifier.size(24.dp)
                )
            }
        }
    }
}

@Composable
private fun PinKey(number: Int, letters: String?, isEnabled: Boolean, onClick: () -> Unit) {
    PinKeyButton(isEnabled, onClick) {
        Box(Modifier.size(76.dp), contentAlignment = Alignment.Center) {
            Text(
                "$number",
                color = palette.ink,
                fontSize = 32.sp,
                fontWeight = FontWeight.Normal,
                textAlign = TextAlign.Center,
                modifier = Modifier.align(Alignment.Center)
            )
            if (letters != null) {
                Text(
                    letters,
                    color = palette.body,
                    fontSize = 9.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = 1.4.sp,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 9.dp)
                )
            }
        }
    }
}

@Composable
private fun PinKeyButton(
    isEnabled: Boolean,
    onClick: () -> Unit,
    content: @Composable () -> Unit
) {
    val p = palette
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.96f else 1f,
        animationSpec = tween(durationMillis = 100, easing = FastOutSlowInEasing),
        label = "keyScale"
    )
    val fill by animateColorAsState(
        targetValue = if (pressed) p.accent.copy(alpha = 0.22f) else p.track,
        animationSpec = tween(durationMillis = 100, easing = FastOutSlowInEasing),
        label = "keyFill"
    )
    Box(
        modifier = Modifier
            .size(76.dp)
            .scale(scale)
            .background(fill, CircleShape)
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = isEnabled,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        content()
    }
}
