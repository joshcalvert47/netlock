package com.joshc.netlock.ui

import android.app.TimePickerDialog
import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Divider
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Totp
import com.joshc.netlock.vm.MainViewModel
import kotlinx.coroutines.delay
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NetlockApp(
    model: MainViewModel,
    onTurnOn: () -> Unit,
    onResume: () -> Unit
) {
    val state by model.state.collectAsStateWithLifecycle()

    NetlockTheme {
        Scaffold(
            topBar = { TopAppBar(title = { Text(stringResource(R.string.app_name)) }) }
        ) { padding ->
            Column(
                modifier = Modifier
                    .padding(padding)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                StatusCard(state)
                FilterCard(
                    state = state,
                    onTurnOn = onTurnOn,
                    onResume = onResume,
                    onPause = model::requestPause,
                    onTurnOff = model::requestStop,
                    onCheck = model::runCanary
                )
                SitesCard(
                    sites = state.sites,
                    onAdd = model::addSite,
                    onRemove = model::requestRemoveSite
                )
                KeywordsCard(
                    keywords = state.keywords,
                    onAdd = model::addKeyword,
                    onRemove = model::requestRemoveKeyword
                )
                QuietHoursCard(
                    enabled = state.scheduleOn,
                    start = state.scheduleStart,
                    end = state.scheduleEnd,
                    onToggle = model::setScheduleEnabled,
                    onStart = model::setScheduleStart,
                    onEnd = model::setScheduleEnd
                )
                PinCard(
                    pinSet = state.pinSet,
                    recoverySet = state.recoverySet,
                    onSet = model::setPin,
                    onRemove = model::removePin,
                    onRecoverySetup = model::enableRecovery,
                    onRecoveryShow = model::showRecovery,
                    onRecoveryRemove = model::removeRecovery
                )
                ManagedCard(
                    owner = state.owner,
                    apps = state.managedApps,
                    locked = state.lockedApps,
                    alwaysOn = state.alwaysOn,
                    uninstallBlocked = state.uninstallBlocked,
                    onToggleApp = model::toggleLockedApp,
                    onAlwaysOn = model::setAlwaysOn,
                    onUninstall = model::setUninstallBlocked,
                    onLockNow = model::lockNow
                )
                LogCard(events = state.events, onClear = model::clearLog)
                LimitsCard()
                Spacer(Modifier.size(12.dp))
            }
        }

        state.message?.let { message ->
            MessageDialog(message = message, onDismiss = model::dismissMessage)
        }

        state.pinDialog?.let { dialog ->
            PinDialog(
                dialog = dialog,
                canRecover = state.pinSet && state.recoverySet,
                onDismiss = model::dismissPin,
                onSubmit = model::submitPin,
                onSubmitRecovery = model::submitRecovery,
                onRecovery = model::startRecovery
            )
        }

        state.recoverySecret?.let { secret ->
            RecoveryDialog(secret = secret, onClose = model::hideRecovery)
        }
    }
}

// MARK: - Status

@Composable
private fun StatusCard(state: MainViewModel.UiState) {
    val headline = when {
        state.revoked -> stringResource(R.string.status_takeover_title)
        state.paused -> stringResource(R.string.status_paused_title)
        state.running -> stringResource(R.string.status_running_title)
        else -> stringResource(R.string.status_off_title)
    }
    val detail = when {
        state.revoked -> stringResource(R.string.status_takeover_detail)
        state.paused -> stringResource(R.string.status_paused_detail)
        state.running -> stringResource(R.string.status_running_detail)
        else -> stringResource(R.string.status_off_detail)
    }
    val tint = if (state.running) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = if (state.running) Icons.Rounded.Shield else Icons.Rounded.Warning,
                    contentDescription = headline,
                    tint = tint,
                    modifier = Modifier.size(34.dp)
                )
                Spacer(Modifier.width(12.dp))
                Column {
                    Text(headline, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                    Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }

            Divider()

            Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Stat(stringResource(R.string.stat_queries), state.queries.toString())
                Stat(stringResource(R.string.stat_blocked), state.blocked.toString())
                Stat(stringResource(R.string.stat_leak), canaryLabel(state))
            }
        }
    }
}

@Composable
private fun Stat(title: String, value: String) {
    Column {
        Text(title, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
    }
}

// MARK: - Filter

@Composable
private fun FilterCard(
    state: MainViewModel.UiState,
    onTurnOn: () -> Unit,
    onResume: () -> Unit,
    onPause: () -> Unit,
    onTurnOff: () -> Unit,
    onCheck: () -> Unit
) {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(R.string.filter_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                stringResource(R.string.filter_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            StatusLine(
                icon = Icons.Rounded.Lock,
                title = stringResource(R.string.line_tunnel),
                value = when {
                    state.running -> stringResource(R.string.tunnel_connected)
                    state.paused -> stringResource(R.string.tunnel_paused)
                    else -> stringResource(R.string.tunnel_off)
                },
                on = state.running
            )
            StatusLine(
                icon = Icons.Rounded.Language,
                title = stringResource(R.string.line_resolver),
                value = stringResource(R.string.resolver_name),
                on = state.running
            )
            StatusLine(
                icon = Icons.Rounded.Shield,
                title = stringResource(R.string.line_leak),
                value = canaryLabel(state),
                on = state.canary == Canary.Result.FILTERED
            )

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                when {
                    state.paused -> {
                        Button(onClick = onResume) {
                            Icon(Icons.Rounded.PlayArrow, contentDescription = null)
                            Spacer(Modifier.width(6.dp))
                            Text(stringResource(R.string.action_resume))
                        }
                    }

                    state.running -> {
                        Button(onClick = onTurnOn) { Text(stringResource(R.string.action_check_again)) }
                        TextButton(onClick = onPause) {
                            Icon(Icons.Rounded.Pause, contentDescription = null)
                            Spacer(Modifier.width(6.dp))
                            Text(stringResource(R.string.action_pause))
                        }
                        TextButton(onClick = onTurnOff) { Text(stringResource(R.string.action_turn_off)) }
                    }

                    else -> {
                        Button(onClick = onTurnOn) { Text(stringResource(R.string.action_turn_on)) }
                        TextButton(onClick = onCheck) { Text(stringResource(R.string.action_run_leak)) }
                    }
                }
            }

            if (state.paused) {
                TextButton(onClick = onTurnOff) { Text(stringResource(R.string.action_remove_filter)) }
            }
        }
    }
}

@Composable
private fun StatusLine(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    title: String,
    value: String,
    on: Boolean
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Text(title, style = MaterialTheme.typography.bodyMedium)
        Spacer(Modifier.weight(1f))
        Text(
            value,
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.SemiBold,
            color = if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

// MARK: - Sites

@Composable
private fun SitesCard(
    sites: List<String>,
    onAdd: (String) -> Unit,
    onRemove: (String) -> Unit
) {
    var input by remember { mutableStateOf("") }

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(stringResource(R.string.sites_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                stringResource(R.string.sites_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(
                    value = input,
                    onValueChange = { input = it },
                    modifier = Modifier.weight(1f),
                    singleLine = true,
                    placeholder = { Text(stringResource(R.string.sites_placeholder)) },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri)
                )
                Spacer(Modifier.width(8.dp))
                IconButton(
                    onClick = {
                        onAdd(input)
                        input = ""
                    }
                ) {
                    Icon(Icons.Rounded.Add, contentDescription = stringResource(R.string.sites_add))
                }
            }

            if (sites.isEmpty()) {
                Text(
                    stringResource(R.string.sites_empty),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            } else {
                sites.forEach { site ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            Icons.Rounded.Language,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Spacer(Modifier.width(10.dp))
                        Text(site, style = MaterialTheme.typography.bodyMedium)
                        Spacer(Modifier.weight(1f))
                        IconButton(onClick = { onRemove(site) }) {
                            Icon(
                                Icons.Rounded.Delete,
                                contentDescription = stringResource(R.string.sites_remove, site),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Keywords

@Composable
private fun KeywordsCard(
    keywords: List<String>,
    onAdd: (String) -> Unit,
    onRemove: (String) -> Unit
) {
    var input by remember { mutableStateOf("") }

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(stringResource(R.string.keywords_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                stringResource(R.string.keywords_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(
                    value = input,
                    onValueChange = { input = it },
                    modifier = Modifier.weight(1f),
                    singleLine = true,
                    placeholder = { Text(stringResource(R.string.keywords_placeholder)) },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii)
                )
                Spacer(Modifier.width(8.dp))
                IconButton(
                    onClick = {
                        onAdd(input)
                        input = ""
                    }
                ) {
                    Icon(Icons.Rounded.Add, contentDescription = stringResource(R.string.keywords_add))
                }
            }

            if (keywords.isEmpty()) {
                Text(
                    stringResource(R.string.keywords_empty),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            } else {
                keywords.forEach { keyword ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(keyword, style = MaterialTheme.typography.bodyMedium)
                        Spacer(Modifier.weight(1f))
                        IconButton(onClick = { onRemove(keyword) }) {
                            Icon(
                                Icons.Rounded.Delete,
                                contentDescription = stringResource(R.string.keywords_remove, keyword),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Quiet hours

@Composable
private fun QuietHoursCard(
    enabled: Boolean,
    start: Int,
    end: Int,
    onToggle: (Boolean) -> Unit,
    onStart: (Int) -> Unit,
    onEnd: (Int) -> Unit
) {
    val context = LocalContext.current

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(R.string.quiet_title),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.weight(1f)
                )
                Switch(checked = enabled, onCheckedChange = onToggle)
            }
            Text(
                stringResource(R.string.quiet_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TextButton(onClick = { pickTime(context, start, onStart) }) {
                    Text(stringResource(R.string.quiet_start, Schedule.label(start)))
                }
                TextButton(onClick = { pickTime(context, end, onEnd) }) {
                    Text(stringResource(R.string.quiet_end, Schedule.label(end)))
                }
            }
            if (enabled) {
                Text(
                    stringResource(R.string.quiet_on, Schedule.label(start), Schedule.label(end)),
                    style = MaterialTheme.typography.bodySmall,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.primary
                )
            }
        }
    }
}

/** The platform's own clock dialog, which already follows the phone's language. */
private fun pickTime(context: Context, minute: Int, onPicked: (Int) -> Unit) {
    TimePickerDialog(
        context,
        { _, hour, min -> onPicked(hour * 60 + min) },
        minute / 60,
        minute % 60,
        true
    ).show()
}

// MARK: - PIN

@Composable
private fun PinCard(
    pinSet: Boolean,
    recoverySet: Boolean,
    onSet: () -> Unit,
    onRemove: () -> Unit,
    onRecoverySetup: () -> Unit,
    onRecoveryShow: () -> Unit,
    onRecoveryRemove: () -> Unit
) {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    Icons.Rounded.Lock,
                    contentDescription = null,
                    modifier = Modifier.size(20.dp),
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Spacer(Modifier.width(10.dp))
                Text(stringResource(R.string.pin_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            }
            Text(
                stringResource(if (pinSet) R.string.pin_on else R.string.pin_off),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (pinSet) {
                    Button(onClick = onSet) { Text(stringResource(R.string.pin_change)) }
                    TextButton(onClick = onRemove) { Text(stringResource(R.string.pin_remove)) }
                } else {
                    Button(onClick = onSet) { Text(stringResource(R.string.pin_set)) }
                }
            }

            if (pinSet) {
                Divider()
                Text(
                    stringResource(R.string.recovery_title),
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold
                )
                Text(
                    stringResource(if (recoverySet) R.string.recovery_on else R.string.recovery_off),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (recoverySet) {
                        TextButton(onClick = onRecoveryShow) { Text(stringResource(R.string.recovery_show)) }
                        TextButton(onClick = onRecoveryRemove) { Text(stringResource(R.string.recovery_disable)) }
                    } else {
                        Button(onClick = onRecoverySetup) { Text(stringResource(R.string.recovery_setup)) }
                    }
                }
            }
        }
    }
}

@Composable
private fun PinDialog(
    dialog: MainViewModel.PinDialog,
    canRecover: Boolean,
    onDismiss: () -> Unit,
    onSubmit: (String) -> Unit,
    onSubmitRecovery: (String) -> Unit,
    onRecovery: () -> Unit
) {
    val recovery = dialog.mode == MainViewModel.PinMode.RECOVER
    val limit = if (recovery) 6 else PinStore.MAX_LENGTH
    var text by remember(dialog.mode, dialog.title) { mutableStateOf("") }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }

    LaunchedEffect(dialog.lockedUntil) {
        while (dialog.lockedUntil > System.currentTimeMillis()) {
            now = System.currentTimeMillis()
            delay(1_000)
        }
        now = System.currentTimeMillis()
    }

    val locked = dialog.lockedUntil > now
    val ready = if (recovery) {
        text.length == 6
    } else {
        text.length in PinStore.MIN_LENGTH..PinStore.MAX_LENGTH && text.all { it.isDigit() }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.pin_dialog_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(dialog.title, style = MaterialTheme.typography.bodyMedium)
                OutlinedTextField(
                    value = text,
                    onValueChange = { input ->
                        text = input.filter { it.isDigit() }.take(limit)
                    },
                    enabled = !locked,
                    singleLine = true,
                    placeholder = {
                        Text(stringResource(if (recovery) R.string.recovery_code_hint else R.string.pin_hint))
                    },
                    visualTransformation = if (recovery) androidx.compose.ui.text.input.VisualTransformation.None
                    else PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    modifier = Modifier.fillMaxWidth()
                )
                dialog.error?.let { error ->
                    Text(
                        error,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error
                    )
                }
                if (!recovery && canRecover && !locked) {
                    TextButton(onClick = onRecovery) { Text(stringResource(R.string.recovery_use)) }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = { if (recovery) onSubmitRecovery(text) else onSubmit(text) },
                enabled = ready && !locked
            ) { Text(stringResource(R.string.ok)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) }
        }
    )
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
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Text(
                    stringResource(R.string.recovery_secret_label),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                SelectionContainer {
                    Text(secret, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium)
                }
                Text(
                    stringResource(R.string.recovery_uri_label),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                SelectionContainer {
                    Text(
                        Totp.uri(secret),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onClose) { Text(stringResource(R.string.close)) }
        }
    )
}

// MARK: - Managed mode

@Composable
private fun ManagedCard(
    owner: Boolean,
    apps: List<AdminManager.ManagedApp>,
    locked: List<String>,
    alwaysOn: Boolean,
    uninstallBlocked: Boolean,
    onToggleApp: (String) -> Unit,
    onAlwaysOn: (Boolean) -> Unit,
    onUninstall: (Boolean) -> Unit,
    onLockNow: () -> Unit
) {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                stringResource(R.string.managed_title),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.SemiBold
            )
            Text(
                stringResource(if (owner) R.string.managed_owner_body else R.string.managed_off_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            if (owner) {
                ToggleRow(stringResource(R.string.managed_always_on), alwaysOn, onAlwaysOn)
                ToggleRow(stringResource(R.string.managed_uninstall), uninstallBlocked, onUninstall)
                TextButton(onClick = onLockNow) { Text(stringResource(R.string.managed_lock_now)) }

                Text(
                    stringResource(R.string.managed_apps),
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold
                )
                if (apps.isEmpty()) {
                    Text(
                        stringResource(R.string.managed_apps_empty),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                } else {
                    // The first 40 keep the screen short enough to use.
                    apps.take(40).forEach { app ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(
                                checked = app.packageName in locked,
                                onCheckedChange = { onToggleApp(app.packageName) }
                            )
                            Text(app.label, style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ToggleRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

// MARK: - Log

@Composable
private fun LogCard(events: List<EventLog.Event>, onClear: () -> Unit) {
    val format = remember { SimpleDateFormat("d MMM HH:mm", Locale.getDefault()) }

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.log_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.weight(1f))
                if (events.isNotEmpty()) {
                    TextButton(onClick = onClear) { Text(stringResource(R.string.log_clear)) }
                }
            }
            Text(
                stringResource(R.string.log_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            if (events.isEmpty()) {
                Text(
                    stringResource(R.string.log_empty),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            } else {
                events.take(12).forEach { event ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(
                            format.format(Date(event.at)),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Text(event.detail, style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }
    }
}

// MARK: - Limits

@Composable
private fun LimitsCard() {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(stringResource(R.string.limits_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                stringResource(R.string.limits_body),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                stringResource(R.string.limits_vpn_slot),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                stringResource(R.string.limits_keywords),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun MessageDialog(message: String, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.ok)) } },
        title = { Text(stringResource(R.string.app_name)) },
        text = { Text(message) }
    )
}

@Composable
private fun canaryLabel(state: MainViewModel.UiState): String = when (state.canary) {
    Canary.Result.FILTERED -> stringResource(R.string.leak_confirmed)
    Canary.Result.LEAKING -> stringResource(R.string.leak_bypassed)
    Canary.Result.UNKNOWN -> stringResource(R.string.leak_not_tested)
}
