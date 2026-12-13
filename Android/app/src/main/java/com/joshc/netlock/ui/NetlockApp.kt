package com.joshc.netlock.ui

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
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Divider
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.joshc.netlock.canary.Canary
import com.joshc.netlock.vm.MainViewModel

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NetlockApp(
    model: MainViewModel,
    onTurnOn: () -> Unit,
    onResume: () -> Unit,
    onPause: () -> Unit,
    onTurnOff: () -> Unit
) {
    val state by model.state.collectAsStateWithLifecycle()

    NetlockTheme {
        Scaffold(
            topBar = { TopAppBar(title = { Text("Netlock") }) }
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
                    onPause = onPause,
                    onTurnOff = onTurnOff,
                    onCheck = model::runCanary
                )
                SitesCard(
                    sites = state.sites,
                    onAdd = model::addSite,
                    onRemove = model::removeSite
                )
                LimitsCard()
                Spacer(Modifier.size(12.dp))
            }
        }

        state.message?.let { message ->
            MessageDialog(message = message, onDismiss = model::dismissMessage)
        }
    }
}

// MARK: - Status

@Composable
private fun StatusCard(state: MainViewModel.UiState) {
    val headline = when {
        state.revoked -> "Another VPN took over"
        state.paused -> "Filter paused"
        state.running -> "Filtering every app"
        else -> "Filter is off"
    }
    val detail = when {
        state.revoked -> "DNS filtering stopped. Turn the filter back on to resume."
        state.paused -> "The tailnet can use the VPN slot. Turn filtering back on when you are done."
        state.running -> "Every app's lookups go through the blocklist, then Cloudflare for Families."
        else -> "No app is filtered until the VPN is turned on."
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
                    contentDescription = null,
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
                Stat("Queries", state.queries.toString())
                Stat("Blocked", state.blocked.toString())
                Stat("Leak check", canaryLabel(state))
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
            Text("Filter VPN", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                "Netlock takes DNS from every app and answers blocked names itself. Only the resolver's address is routed into the tunnel, so web traffic keeps its normal path.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            StatusLine(
                icon = Icons.Rounded.Lock,
                title = "Tunnel",
                value = when {
                    state.running -> "Connected"
                    state.paused -> "Paused"
                    else -> "Off"
                },
                on = state.running
            )
            StatusLine(
                icon = Icons.Rounded.Language,
                title = "Resolver",
                value = "Cloudflare for Families",
                on = state.running
            )
            StatusLine(
                icon = Icons.Rounded.Shield,
                title = "Leak check",
                value = canaryLabel(state),
                on = state.canary == Canary.Result.FILTERED
            )

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                when {
                    state.paused -> {
                        Button(onClick = onResume) {
                            Icon(Icons.Rounded.PlayArrow, contentDescription = null)
                            Spacer(Modifier.width(6.dp))
                            Text("Resume filtering")
                        }
                    }

                    state.running -> {
                        Button(onClick = onTurnOn) { Text("Check again") }
                        TextButton(onClick = onPause) {
                            Icon(Icons.Rounded.Pause, contentDescription = null)
                            Spacer(Modifier.width(6.dp))
                            Text("Pause")
                        }
                        TextButton(onClick = onTurnOff) { Text("Turn off") }
                    }

                    else -> {
                        Button(onClick = onTurnOn) { Text("Turn on filter VPN") }
                        TextButton(onClick = onCheck) { Text("Run leak check") }
                    }
                }
            }

            if (state.paused) {
                TextButton(onClick = onTurnOff) { Text("Remove the filter instead") }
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
            Text("Extra blocked sites", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                "On top of the bundled list. Up to 50 sites.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(
                    value = input,
                    onValueChange = { input = it },
                    modifier = Modifier.weight(1f),
                    singleLine = true,
                    placeholder = { Text("example.com") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri)
                )
                Spacer(Modifier.width(8.dp))
                IconButton(
                    onClick = {
                        onAdd(input)
                        input = ""
                    }
                ) {
                    Icon(Icons.Rounded.Add, contentDescription = "Add site")
                }
            }

            if (sites.isEmpty()) {
                Text(
                    "Nothing added yet.",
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
                                contentDescription = "Remove $site",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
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
            Text("Android limits", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                "This build is the filter, and it works on any phone. Android has no Screen Time equivalent, so app locks, browser blocking, install blocking and the system lock that follows a dropped tunnel cannot be applied by a normal app. Those need Device Owner mode or an Accessibility service.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Text(
                "A VPN app still takes the one VPN slot, which stops the filter. Turn the filter back on to close the gap.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun MessageDialog(message: String, onDismiss: () -> Unit) {
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onClick = onDismiss) { Text("OK") } },
        title = { Text("Netlock") },
        text = { Text(message) }
    )
}

private fun canaryLabel(state: MainViewModel.UiState): String = when (state.canary) {
    Canary.Result.FILTERED -> "Confirmed"
    Canary.Result.LEAKING -> "Bypassed"
    Canary.Result.UNKNOWN -> "Not tested"
}
