package com.joshc.netlock.parent

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.People
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.text.DateFormat
import java.util.Date
import java.util.Locale

private val Ink = Color(0xFF101828)
private val BodyText = Color(0xFF475467)
private val Accent = Color(0xFF2563EB)
private val Page = Color(0xFFF5F7FB)
private val Danger = Color(0xFFD92D20)
private val Good = Color(0xFF12B76A)
private val Warning = Color(0xFFF79009)
private val Outline = Color(0xFFE4E7EC)

private val ParentColors = lightColorScheme(
    primary = Accent,
    onPrimary = Color.White,
    background = Page,
    onBackground = Ink,
    surface = Color.White,
    onSurface = Ink,
    error = Danger
)

@Composable
fun ParentApp(model: ParentModel) {
    val state by model.state.collectAsStateWithLifecycle()

    MaterialTheme(colorScheme = ParentColors) {
        Surface(Modifier.fillMaxSize(), color = Page) {
            if (state.token == null) {
                ConnectScreen(state = state, onClaim = model::claimCode)
            } else {
                ChildrenScreen(
                    state = state,
                    onRefresh = model::refresh,
                    onAddChild = { model.showAddChild(true) },
                    onOpenChild = model::openChild,
                    onOpenSettings = { model.showSettings(true) }
                )
            }

            val addChild = state.showAddChild
            if (addChild) {
                AddChildDialog(
                    state = state,
                    onCancel = {
                        model.showAddChild(false)
                        model.dismissMessage()
                    },
                    onClaim = model::claimCode
                )
            }

            if (state.openChildId != null) {
                val child = state.children.firstOrNull { it.childId == state.openChildId }
                if (child != null) {
                    ChildDetailDialog(
                        child = child,
                        state = state,
                        onClose = { model.openChild(null) },
                        onSave = { settings -> model.saveSettings(child.childId, settings) },
                        onRename = { name -> model.rename(child.childId, name) },
                        onUnlink = { model.unlink(child.childId) }
                    )
                }
            }

            if (state.showSettings) {
                ParentSettingsDialog(
                    state = state,
                    onDismiss = { model.showSettings(false) },
                    onSaveName = model::setParentName,
                    onDisconnect = {
                        model.showSettings(false)
                        model.disconnect()
                    }
                )
            }

            if (!addChild && (state.message != null || state.error != null)) {
                AlertDialog(
                    onDismissRequest = model::dismissMessage,
                    title = { Text(if (state.message != null) "Netlock Parent" else "Something went wrong") },
                    text = { Text(state.message ?: state.error.orEmpty()) },
                    confirmButton = {
                        TextButton(onClick = model::dismissMessage) { Text("OK") }
                    }
                )
            }
        }
    }
}

// MARK: - Connect screen

@Composable
private fun ConnectScreen(state: ParentModel.State, onClaim: (String) -> Unit) {
    var code by remember { mutableStateOf("") }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .verticalScroll(rememberScrollState())
            .padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Icon(
            Icons.Rounded.People,
            contentDescription = null,
            tint = Accent,
            modifier = Modifier.size(56.dp)
        )
        Spacer(Modifier.height(16.dp))
        Text("Netlock Parent", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = Ink)
        Spacer(Modifier.height(8.dp))
        Text(
            "Link this phone to your child's phone. You can then change its protection settings from here.",
            fontSize = 15.sp,
            color = BodyText
        )
        Spacer(Modifier.height(24.dp))
        Card(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(18.dp),
            colors = CardDefaults.cardColors(containerColor = Color.White)
        ) {
            Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Get the code on the child phone", fontWeight = FontWeight.SemiBold, color = Ink)
                Text(
                    "Open Netlock on the child phone. Go to Settings, then Family Link, then Link to a Parent. Tap Get Link Code.",
                    fontSize = 14.sp,
                    color = BodyText
                )
                OutlinedTextField(
                    value = code,
                    onValueChange = { raw ->
                        code = raw.uppercase(Locale.US)
                            .replace(Regex("[^A-Z0-9]"), "")
                            .take(8)
                    },
                    label = { Text("8-character code") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.Characters,
                        keyboardType = KeyboardType.Ascii
                    ),
                    modifier = Modifier.fillMaxWidth()
                )
                if (state.error != null) {
                    Text(state.error, color = Danger, fontSize = 14.sp)
                }
                Button(
                    onClick = { onClaim(code) },
                    enabled = !state.isSaving,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    if (state.isSaving) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(18.dp),
                            color = Color.White,
                            strokeWidth = 2.dp
                        )
                        Spacer(Modifier.width(8.dp))
                    }
                    Text("Link Child Phone")
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(
            "Both phones use the same family server. Each family can only see and change its own children.",
            fontSize = 12.sp,
            color = BodyText
        )
    }
}

// MARK: - Children list

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ChildrenScreen(
    state: ParentModel.State,
    onRefresh: () -> Unit,
    onAddChild: () -> Unit,
    onOpenChild: (String) -> Unit,
    onOpenSettings: () -> Unit
) {
    Scaffold(
        containerColor = Page,
        topBar = {
            TopAppBar(
                title = { Text("Netlock Parent", fontWeight = FontWeight.Bold) },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = Page,
                    titleContentColor = Ink,
                    actionIconContentColor = Ink
                ),
                actions = {
                    IconButton(onClick = onRefresh) {
                        Icon(Icons.Rounded.Refresh, contentDescription = "Refresh")
                    }
                    IconButton(onClick = onOpenSettings) {
                        Icon(Icons.Rounded.Settings, contentDescription = "Settings")
                    }
                }
            )
        }
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(horizontal = 16.dp)
        ) {
            if (state.isLoading && state.children.isEmpty()) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
            } else if (state.children.isEmpty()) {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Icon(
                        Icons.Rounded.PhoneAndroid,
                        contentDescription = null,
                        tint = Accent,
                        modifier = Modifier.size(48.dp)
                    )
                    Spacer(Modifier.height(12.dp))
                    Text("No child phones yet", fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = Ink)
                    Spacer(Modifier.height(8.dp))
                    Text(
                        "On the child's phone, open Netlock, go to Settings, then Family Link, then Link to a Parent. Tap Get Link Code. Then tap Add a Child here and type the code.",
                        fontSize = 14.sp,
                        color = BodyText
                    )
                    Spacer(Modifier.height(20.dp))
                    Button(onClick = onAddChild) {
                        Icon(Icons.Rounded.Add, contentDescription = null)
                        Spacer(Modifier.width(6.dp))
                        Text("Add a Child")
                    }
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Text(
                        if (state.children.size == 1) "1 child phone" else "${state.children.size} child phones",
                        fontSize = 13.sp,
                        color = BodyText,
                        modifier = Modifier.padding(top = 4.dp)
                    )
                    for (child in state.children) {
                        ChildCard(child = child, onClick = { onOpenChild(child.childId) })
                    }
                    OutlinedButton(onClick = onAddChild, modifier = Modifier.fillMaxWidth()) {
                        Icon(Icons.Rounded.Add, contentDescription = null)
                        Spacer(Modifier.width(6.dp))
                        Text("Add a Child")
                    }
                    Spacer(Modifier.height(16.dp))
                }
            }
        }
    }
}

@Composable
private fun ChildCard(child: ChildRecord, onClick: () -> Unit) {
    Card(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick),
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = Color.White)
    ) {
        Row(
            modifier = Modifier.padding(16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .background(Accent.copy(alpha = 0.12f), RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Rounded.PhoneAndroid, contentDescription = null, tint = Accent)
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(child.name, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = Ink)
                val device = listOf(child.platform, child.model).filter { it.isNotBlank() }.joinToString(" · ")
                if (device.isNotBlank()) {
                    Text(device, fontSize = 13.sp, color = BodyText)
                }
                Spacer(Modifier.height(4.dp))
                Text(statusText(child), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = statusColor(child))
                Text("Last seen: ${lastSeenText(child.status.lastSeen)}", fontSize = 12.sp, color = BodyText)
            }
            val alerts = child.events.size
            if (alerts > 0) {
                Text(
                    "$alerts",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    color = Warning,
                    modifier = Modifier
                        .background(Warning.copy(alpha = 0.12f), RoundedCornerShape(10.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                )
            }
        }
    }
}

private fun statusText(child: ChildRecord): String = when {
    child.status.revoked -> "Protection is off"
    child.status.paused -> "Paused"
    child.status.running -> "Protected"
    else -> "Waiting for status"
}

private fun statusColor(child: ChildRecord): Color = when {
    child.status.revoked -> Danger
    child.status.paused -> Warning
    child.status.running -> Good
    else -> BodyText
}

private fun lastSeenText(ms: Long): String {
    if (ms <= 0) return "Never"
    val diff = System.currentTimeMillis() - ms
    return when {
        diff < 60_000 -> "Just now"
        diff < 3_600_000 -> "${diff / 60_000} min ago"
        diff < 86_400_000 -> "${diff / 3_600_000} h ago"
        else -> DateFormat.getDateInstance(DateFormat.SHORT).format(Date(ms))
    }
}

// MARK: - Add child dialog

@Composable
private fun AddChildDialog(
    state: ParentModel.State,
    onCancel: () -> Unit,
    onClaim: (String) -> Unit
) {
    var code by remember { mutableStateOf("") }
    Dialog(onDismissRequest = onCancel) {
        Card(
            shape = RoundedCornerShape(22.dp),
            colors = CardDefaults.cardColors(containerColor = Color.White)
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = 480.dp)
                    .padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text("Link a Child Phone", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Ink)
                Text(
                    "On the child phone, open Netlock. Go to Settings, then Family Link, then Link to a Parent. Tap Get Link Code. Type the 8-character code here.",
                    fontSize = 14.sp,
                    color = BodyText
                )
                OutlinedTextField(
                    value = code,
                    onValueChange = { raw ->
                        code = raw.uppercase(Locale.US)
                            .replace(Regex("[^A-Z0-9]"), "")
                            .take(8)
                    },
                    label = { Text("8-character code") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        capitalization = KeyboardCapitalization.Characters,
                        keyboardType = KeyboardType.Ascii
                    ),
                    modifier = Modifier.fillMaxWidth()
                )
                if (state.error != null) {
                    Text(state.error, color = Danger, fontSize = 14.sp)
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End
                ) {
                    TextButton(onClick = onCancel, enabled = !state.isSaving) { Text("Cancel") }
                    Spacer(Modifier.width(8.dp))
                    Button(onClick = { onClaim(code) }, enabled = !state.isSaving && code.length == 8) {
                        if (state.isSaving) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(18.dp),
                                color = Color.White,
                                strokeWidth = 2.dp
                            )
                            Spacer(Modifier.width(8.dp))
                        }
                        Text("Link Child")
                    }
                }
            }
        }
    }
}

// MARK: - Child detail

@Composable
private fun ChildDetailDialog(
    child: ChildRecord,
    state: ParentModel.State,
    onClose: () -> Unit,
    onSave: (ChildSettings) -> Unit,
    onRename: (String) -> Unit,
    onUnlink: () -> Unit
) {
    var draft by remember(child.childId, child.settings.version, child.settings.updatedAt) {
        mutableStateOf(child.settings)
    }
    var detailError by remember(child.childId) { mutableStateOf<String?>(null) }
    var renameText by remember(child.childId, child.name) { mutableStateOf(child.name) }
    var confirmUnlink by remember { mutableStateOf(false) }

    fun edit(change: (ChildSettings) -> ChildSettings) {
        detailError = null
        draft = change(draft)
    }

    Dialog(
        onDismissRequest = onClose,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(Page)
                .statusBarsPadding()
                .navigationBarsPadding()
                .imePadding()
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(onClick = onClose) {
                    Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
                }
                Column(Modifier.weight(1f)) {
                    Text(child.name, fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Ink)
                    Text("Family settings", fontSize = 12.sp, color = BodyText)
                }
                Button(onClick = { onSave(draft) }, enabled = !state.isSaving) {
                    if (state.isSaving) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            color = Color.White,
                            strokeWidth = 2.dp
                        )
                        Spacer(Modifier.width(6.dp))
                    }
                    Text("Save")
                }
            }
            HorizontalDivider(color = Outline)
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                // Status
                Section(title = "Status") {
                    Text(statusText(child), fontWeight = FontWeight.SemiBold, color = statusColor(child))
                    Text("Last seen: ${lastSeenText(child.status.lastSeen)}", fontSize = 13.sp, color = BodyText)
                    Text(
                        "Queries: ${child.status.queries} · Blocked: ${child.status.blocked}",
                        fontSize = 13.sp,
                        color = BodyText
                    )
                    if (child.status.appVersion.isNotBlank()) {
                        Text("Netlock version: ${child.status.appVersion}", fontSize = 13.sp, color = BodyText)
                    }
                }

                // Protection
                Section(title = "Protection") {
                    ToggleRow(
                        title = "Adult filter",
                        subtitle = "Blocks adult sites and safe search",
                        checked = draft.adultFilter,
                        onChange = { value -> edit { it.copy(adultFilter = value) } }
                    )
                    HorizontalDivider(color = Outline)
                    ToggleRow(
                        title = "Pause restrictions",
                        subtitle = "Lifts app limits and quiet hours until turned off",
                        checked = draft.paused,
                        onChange = { value -> edit { it.copy(paused = value) } }
                    )
                }

                // Quiet hours
                Section(
                    title = "Quiet hours",
                    footer = "During quiet hours the child phone blocks apps until the end time."
                ) {
                    ToggleRow(
                        title = "Quiet hours",
                        checked = draft.quietOn,
                        onChange = { value -> edit { it.copy(quietOn = value) } }
                    )
                    if (draft.quietOn) {
                        HorizontalDivider(color = Outline)
                        MinuteStepper(
                            label = "Start",
                            minute = draft.quietStart,
                            onMinute = { value -> edit { it.copy(quietStart = value) } }
                        )
                        HorizontalDivider(color = Outline)
                        MinuteStepper(
                            label = "End",
                            minute = draft.quietEnd,
                            onMinute = { value -> edit { it.copy(quietEnd = value) } }
                        )
                    }
                }

                // Daily limit
                Section(
                    title = "Daily limit",
                    footer = "The daily limit stops all apps after the chosen minutes a day."
                ) {
                    ToggleRow(
                        title = "Daily limit",
                        checked = draft.dailyLimit > 0,
                        onChange = { value ->
                            edit { it.copy(dailyLimit = if (value) 120 else 0) }
                        }
                    )
                    if (draft.dailyLimit > 0) {
                        HorizontalDivider(color = Outline)
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text("Minutes a day", Modifier.weight(1f), color = Ink, fontSize = 15.sp)
                            OutlinedButton(
                                onClick = {
                                    edit { it.copy(dailyLimit = (it.dailyLimit - 15).coerceIn(15, 12 * 60)) }
                                }
                            ) { Text("−") }
                            Text(
                                "${draft.dailyLimit}",
                                modifier = Modifier.padding(horizontal = 14.dp),
                                fontWeight = FontWeight.Bold,
                                fontSize = 17.sp,
                                color = Ink
                            )
                            OutlinedButton(
                                onClick = {
                                    edit { it.copy(dailyLimit = (it.dailyLimit + 15).coerceIn(15, 12 * 60)) }
                                }
                            ) { Text("+") }
                        }
                    }
                }

                // Device protection
                Section(title = "Device protection") {
                    ToggleRow(
                        title = "Block uninstall",
                        subtitle = "The child cannot remove Netlock",
                        checked = draft.denyRemoval,
                        onChange = { value -> edit { it.copy(denyRemoval = value) } }
                    )
                    HorizontalDivider(color = Outline)
                    ToggleRow(
                        title = "Block app installs",
                        subtitle = "The child cannot install new apps",
                        checked = draft.denyInstalls,
                        onChange = { value -> edit { it.copy(denyInstalls = value) } }
                    )
                    HorizontalDivider(color = Outline)
                    ToggleRow(
                        title = "Allow other VPN apps",
                        subtitle = "The child can start another VPN app",
                        checked = draft.allowOtherVPN,
                        onChange = { value -> edit { it.copy(allowOtherVPN = value) } }
                    )
                }

                // Blocked apps
                Section(
                    title = "Blocked apps",
                    footer = if (child.installedApps.isEmpty()) {
                        "No app list from this child phone yet. The child phone sends its app list after a sync."
                    } else {
                        "Choose the apps the child cannot open. The child phone sends this list on each sync."
                    }
                ) {
                    if (child.installedApps.isNotEmpty()) {
                        val blocked = draft.blockedApps.toSet()
                        for (app in child.installedApps.sortedBy { it.name.lowercase(Locale.US) }) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        edit {
                                            val next = it.blockedApps.toMutableSet()
                                            if (next.contains(app.id)) next.remove(app.id) else next.add(app.id)
                                            it.copy(blockedApps = next.toList())
                                        }
                                    }
                                    .padding(vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Checkbox(
                                    checked = blocked.contains(app.id),
                                    onCheckedChange = { checked ->
                                        edit {
                                            val next = it.blockedApps.toMutableSet()
                                            if (checked) next.add(app.id) else next.remove(app.id)
                                            it.copy(blockedApps = next.toList())
                                        }
                                    }
                                )
                                Column(Modifier.weight(1f)) {
                                    Text(app.name, color = Ink, fontSize = 15.sp)
                                    Text(app.id, color = BodyText, fontSize = 11.sp)
                                }
                            }
                        }
                    }
                }

                // Blocked sites
                Section(
                    title = "Blocked sites",
                    footer = "Up to 50 sites. These are blocked in every app by the filter VPN."
                ) {
                    var newSite by remember(child.childId) { mutableStateOf("") }
                    for (site in draft.sites) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(site, Modifier.weight(1f), color = Ink, fontSize = 15.sp)
                            IconButton(onClick = {
                                edit { current -> current.copy(sites = current.sites.filterNot { it == site }) }
                            }) {
                                Icon(Icons.Rounded.Close, contentDescription = "Remove $site", tint = Danger)
                            }
                        }
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        OutlinedTextField(
                            value = newSite,
                            onValueChange = { newSite = it },
                            label = { Text("Add a site") },
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        Spacer(Modifier.width(8.dp))
                        Button(onClick = {
                            val domain = normalizeDomain(newSite)
                            when {
                                domain == null -> detailError = "Enter a site name like example.com."
                                draft.sites.contains(domain) -> detailError = "That site is already in the list."
                                draft.sites.size >= 50 -> detailError = "You can block up to 50 sites."
                                else -> {
                                    newSite = ""
                                    edit { it.copy(sites = it.sites + domain) }
                                }
                            }
                        }) { Text("Add") }
                    }
                }

                // Allowed sites
                Section(
                    title = "Allowed sites",
                    footer = "An allowed site wins over the blocklist on the child phone. A timed site stops working when its time runs out."
                ) {
                    var newAllow by remember(child.childId) { mutableStateOf("") }
                    var duration by remember(child.childId) { mutableStateOf(AllowDuration.ONE_DAY) }
                    for (entry in draft.allow) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(entry.domain, color = Ink, fontSize = 15.sp)
                                Text(expiryText(entry.until), color = BodyText, fontSize = 12.sp)
                            }
                            IconButton(onClick = {
                                edit { current ->
                                    current.copy(allow = current.allow.filterNot { it.domain == entry.domain })
                                }
                            }) {
                                Icon(Icons.Rounded.Close, contentDescription = "Remove ${entry.domain}", tint = Danger)
                            }
                        }
                    }
                    OutlinedTextField(
                        value = newAllow,
                        onValueChange = { newAllow = it },
                        label = { Text("Add an allowed site") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        for (option in AllowDuration.entries) {
                            FilterChip(
                                selected = duration == option,
                                onClick = { duration = option },
                                label = { Text(option.label, fontSize = 12.sp) },
                                modifier = Modifier.weight(1f)
                            )
                        }
                    }
                    Button(
                        onClick = {
                            val domain = normalizeDomain(newAllow)
                            when {
                                domain == null -> detailError = "Enter a site name like example.com."
                                draft.allow.none { it.domain == domain } && draft.allow.size >= 50 ->
                                    detailError = "You can allow up to 50 sites."
                                else -> {
                                    val until = duration.millis?.let { System.currentTimeMillis() + it }
                                    newAllow = ""
                                    edit { current ->
                                        current.copy(
                                            allow = current.allow.filterNot { it.domain == domain } +
                                                AllowedSite(domain, until)
                                        )
                                    }
                                }
                            }
                        },
                        modifier = Modifier.align(Alignment.End)
                    ) { Text("Add Allowed Site") }
                }

                if (detailError != null) {
                    Text(detailError!!, color = Danger, fontSize = 14.sp)
                }

                // Activity
                Section(title = "Activity") {
                    if (child.events.isEmpty()) {
                        Text("No activity reported by this child phone yet.", fontSize = 14.sp, color = BodyText)
                    } else {
                        for (event in child.events.take(30)) {
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
                                verticalAlignment = Alignment.Top
                            ) {
                                Text(event.detail.ifBlank { event.kind }, Modifier.weight(1f), fontSize = 14.sp, color = Ink)
                                Spacer(Modifier.width(8.dp))
                                Text(
                                    DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
                                        .format(Date(event.at)),
                                    fontSize = 12.sp,
                                    color = BodyText
                                )
                            }
                        }
                    }
                }

                // This child
                Section(title = "This child phone") {
                    Text("Name", fontSize = 13.sp, color = BodyText)
                    OutlinedTextField(
                        value = renameText,
                        onValueChange = { renameText = it.take(60) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Button(
                        onClick = {
                            val clean = renameText.trim()
                            if (clean.isNotEmpty()) onRename(clean)
                        },
                        enabled = renameText.trim().isNotEmpty() && renameText.trim() != child.name
                    ) { Text("Save Name") }
                    HorizontalDivider(color = Outline)
                    OutlinedButton(
                        onClick = { confirmUnlink = true },
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = Danger),
                        modifier = Modifier.fillMaxWidth()
                    ) { Text("Unlink This Child Phone") }
                }

                Button(
                    onClick = { onSave(draft) },
                    enabled = !state.isSaving,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    if (state.isSaving) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(18.dp),
                            color = Color.White,
                            strokeWidth = 2.dp
                        )
                        Spacer(Modifier.width(8.dp))
                    }
                    Text("Save Changes")
                }
                Spacer(Modifier.height(16.dp))
            }
        }
    }

    if (confirmUnlink) {
        AlertDialog(
            onDismissRequest = { confirmUnlink = false },
            title = { Text("Unlink this child phone?") },
            text = {
                Text("The child phone stops syncing with this phone. Its filter keeps working with the settings already applied.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmUnlink = false
                        onUnlink()
                    },
                    colors = ButtonDefaults.textButtonColors(contentColor = Danger)
                ) { Text("Unlink") }
            },
            dismissButton = {
                TextButton(onClick = { confirmUnlink = false }) { Text("Cancel") }
            }
        )
    }
}

private enum class AllowDuration(val label: String, val millis: Long?) {
    ONE_HOUR("1 hour", 60 * 60 * 1000L),
    ONE_DAY("1 day", 24 * 60 * 60 * 1000L),
    ONE_WEEK("1 week", 7 * 24 * 60 * 60 * 1000L),
    ALWAYS("Always", null)
}

private fun expiryText(until: Long?): String {
    if (until == null || until <= 0) return "Always"
    if (until <= System.currentTimeMillis()) return "Expired"
    return "Until " + DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(until))
}

private fun normalizeDomain(raw: String): String? {
    var name = raw.trim().lowercase(Locale.US)
        .removePrefix("https://")
        .removePrefix("http://")
    name = name.substringBefore('/').removeSuffix(".")
    if (!name.contains(".") || name.contains(" ") || name.length > 253) return null
    return name
}

// MARK: - Parent settings

@Composable
private fun ParentSettingsDialog(
    state: ParentModel.State,
    onDismiss: () -> Unit,
    onSaveName: (String) -> Unit,
    onDisconnect: () -> Unit
) {
    var name by remember(state.parentName) { mutableStateOf(state.parentName) }
    var confirmDisconnect by remember { mutableStateOf(false) }

    Dialog(onDismissRequest = onDismiss) {
        Card(
            shape = RoundedCornerShape(22.dp),
            colors = CardDefaults.cardColors(containerColor = Color.White)
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = 480.dp)
                    .padding(20.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text("Settings", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Ink)

                Text("This parent phone", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = BodyText)
                Text("The child phone shows this name when it is linked.", fontSize = 13.sp, color = BodyText)
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(60) },
                    label = { Text("Parent phone name") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Button(
                    onClick = { onSaveName(name) },
                    enabled = name.trim().isNotEmpty(),
                    modifier = Modifier.align(Alignment.End)
                ) { Text("Save Name") }

                HorizontalDivider(color = Outline)

                Text("Server", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = BodyText)
                Text(
                    "Both apps use the same public family server. Each family can only read and change its own children.",
                    fontSize = 13.sp,
                    color = BodyText
                )
                Text(
                    "The family server stores the link between this phone and each child phone, the settings you change, a short list of child events, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens.",
                    fontSize = 13.sp,
                    color = BodyText
                )

                HorizontalDivider(color = Outline)

                OutlinedButton(
                    onClick = { confirmDisconnect = true },
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = Danger),
                    modifier = Modifier.fillMaxWidth()
                ) { Text("Disconnect This Parent Phone") }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End
                ) {
                    TextButton(onClick = onDismiss) { Text("Close") }
                }
            }
        }
    }

    if (confirmDisconnect) {
        AlertDialog(
            onDismissRequest = { confirmDisconnect = false },
            title = { Text("Disconnect this parent phone?") },
            text = {
                Text("This forgets the parent link on this phone. Children stay linked until you unlink them on the child phone or pair them again.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmDisconnect = false
                        onDisconnect()
                    },
                    colors = ButtonDefaults.textButtonColors(contentColor = Danger)
                ) { Text("Disconnect") }
            },
            dismissButton = {
                TextButton(onClick = { confirmDisconnect = false }) { Text("Cancel") }
            }
        )
    }
}

// MARK: - Shared parts

@Composable
private fun Section(
    title: String,
    footer: String? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            title,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = BodyText,
            modifier = Modifier.padding(horizontal = 4.dp)
        )
        Card(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(16.dp),
            colors = CardDefaults.cardColors(containerColor = Color.White)
        ) {
            Column(
                modifier = Modifier.padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                content = content
            )
        }
        if (footer != null) {
            Text(
                footer,
                fontSize = 12.sp,
                color = BodyText,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
        }
    }
}

@Composable
private fun ToggleRow(
    title: String,
    checked: Boolean,
    onChange: (Boolean) -> Unit,
    subtitle: String? = null
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onChange(!checked) }
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, color = Ink)
            if (subtitle != null) {
                Text(subtitle, fontSize = 12.sp, color = BodyText)
            }
        }
        Spacer(Modifier.width(8.dp))
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

@Composable
private fun MinuteStepper(label: String, minute: Int, onMinute: (Int) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, Modifier.weight(1f), color = Ink, fontSize = 15.sp)
        OutlinedButton(onClick = { onMinute((minute - 30 + 1440) % 1440) }) { Text("−") }
        Text(
            formatMinute(minute),
            modifier = Modifier.padding(horizontal = 14.dp),
            fontWeight = FontWeight.Bold,
            fontSize = 17.sp,
            color = Ink
        )
        OutlinedButton(onClick = { onMinute((minute + 30) % 1440) }) { Text("+") }
    }
}

private fun formatMinute(minute: Int): String {
    val m = ((minute % 1440) + 1440) % 1440
    return String.format(Locale.US, "%02d:%02d", m / 60, m % 60)
}
