package com.joshc.netlock.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.LinkOff
import androidx.compose.material.icons.rounded.People
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.joshc.netlock.R
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.family.FamilyLink
import com.joshc.netlock.family.SiteRequest
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.delay

/** The sheet a parent uses on the child phone to link it to their own phone. */
@Composable
fun FamilyLinkSheet(
    family: FamilyLink.State,
    blockedSites: List<String>,
    onDismiss: () -> Unit,
    onGetCode: () -> Unit,
    onCancelPairing: () -> Unit,
    onSyncNow: () -> Unit,
    onRequestSite: (String, String) -> Unit,
    onUnlink: () -> Unit,
    onSavePhoneName: (String) -> Unit
) {
    val p = palette
    var now by remember { mutableStateOf(System.currentTimeMillis()) }
    // Keyed on the code, so the tick stops as soon as the code is gone.
    LaunchedEffect(family.linkCode, family.codeExpiresAt) {
        if (family.linkCode == null) return@LaunchedEffect
        while (true) {
            now = System.currentTimeMillis()
            delay(1000)
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(p.background.copy(alpha = 0.72f)),
            contentAlignment = Alignment.Center
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = 560.dp)
                    .fillMaxWidth()
                    .padding(16.dp)
                    .heightIn(max = 720.dp)
                    .background(p.card, RoundedCornerShape(22.dp))
                    .verticalScroll(rememberScrollState())
                    .padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        SymbolTile(Icons.Rounded.People, p.accent)
                        Text(
                            stringResource(R.string.family_sheet_title),
                            color = p.ink,
                            fontSize = 22.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                    TextButton(onClick = onDismiss) {
                        Text(stringResource(R.string.close), color = p.accent, fontWeight = FontWeight.Bold)
                    }
                }

                PhoneNameCard(
                    family = family,
                    onSave = onSavePhoneName
                )

                when {
                    family.linked -> LinkedCard(family, blockedSites, onSyncNow, onRequestSite, onUnlink)
                    family.linkCode != null -> CodeCard(family, now, onCancelPairing)
                    else -> SetupCard(family, onGetCode)
                }

                family.lastError?.let { error ->
                    Text(error, color = p.red, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }

                Text(
                    stringResource(R.string.family_note),
                    color = p.body,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun PhoneNameCard(family: FamilyLink.State, onSave: (String) -> Unit) {
    val p = palette
    var draft by remember(family.phoneName) { mutableStateOf(family.phoneName) }
    CardGroup(title = stringResource(R.string.family_phone_name_title)) {
        Text(
            stringResource(R.string.family_phone_name_note),
            color = p.body,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        OutlinedTextField(
            value = draft,
            onValueChange = { draft = it.take(60) },
            placeholder = { Text(stringResource(R.string.family_phone_name_placeholder)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        GlassButton(
            text = stringResource(R.string.family_phone_name_save),
            onClick = { onSave(draft) },
            prominent = false,
            enabled = draft.trim() != family.phoneName
        )
    }
}

@Composable
private fun SetupCard(family: FamilyLink.State, onGetCode: () -> Unit) {
    val p = palette
    CardGroup(title = stringResource(R.string.family_setup_title)) {
        Text(
            stringResource(R.string.family_setup_body),
            color = p.body,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        Spacer(Modifier.padding(top = 4.dp))
        GlassButton(
            text = stringResource(
                if (family.isPairing) R.string.family_getting_code else R.string.family_get_code
            ),
            onClick = onGetCode,
            enabled = !family.isPairing
        )
    }
}

@Composable
private fun CodeCard(family: FamilyLink.State, now: Long, onCancel: () -> Unit) {
    val p = palette
    val secondsLeft = ((family.codeExpiresAt - now) / 1000L).coerceAtLeast(0L)
    val countdown = String.format("%d:%02d", secondsLeft / 60, secondsLeft % 60)
    val codeText = family.linkCode.orEmpty().map { it.toString() }.joinToString(" ")
    val fontScale = LocalDensity.current.fontScale
    CardGroup(title = stringResource(R.string.family_code_title)) {
        SelectionContainer {
            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(p.accent.copy(alpha = 0.12f), RoundedCornerShape(14.dp))
                    .padding(horizontal = 10.dp, vertical = 14.dp),
                contentAlignment = Alignment.Center
            ) {
                // Monospace glyphs are about 0.62 of the font size. Shrink the
                // code so it stays on one line, even with large system fonts.
                val chars = codeText.length.coerceAtLeast(1)
                val fit = (maxWidth.value / (chars * 0.62f * fontScale)).coerceIn(12f, 32f)
                Text(
                    codeText,
                    color = p.accent,
                    fontSize = fit.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    softWrap = false,
                    textAlign = TextAlign.Center
                )
            }
        }
        QrCodeImage(
            text = "netlock-pair:${family.linkCode.orEmpty()}",
            size = 180.dp,
            contentDescription = stringResource(R.string.family_qr_description),
            modifier = Modifier.align(Alignment.CenterHorizontally)
        )
        Text(
            stringResource(R.string.family_qr_hint),
            color = p.body,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )
        Text(
            if (secondsLeft > 0) stringResource(R.string.family_expires_in, countdown)
            else stringResource(R.string.family_expired),
            color = if (secondsLeft > 0) p.body else p.red,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
        Text(
            stringResource(R.string.family_waiting),
            color = p.body,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        GlassButton(
            text = stringResource(R.string.family_cancel),
            onClick = onCancel,
            prominent = false
        )
    }
}

@Composable
private fun LinkedCard(
    family: FamilyLink.State,
    blockedSites: List<String>,
    onSyncNow: () -> Unit,
    onRequestSite: (String, String) -> Unit,
    onUnlink: () -> Unit
) {
    val p = palette
    val syncText = if (family.lastSyncAt > 0) {
        DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(family.lastSyncAt))
    } else null
    CardGroup(
        title = stringResource(
            R.string.family_linked_to,
            family.parentName ?: stringResource(R.string.family_linked_default)
        )
    ) {
        StatusRow(
            symbol = Icons.Rounded.People,
            title = stringResource(R.string.family_title),
            value = stringResource(R.string.status_on),
            isOn = true
        )
        Text(
            if (syncText != null) stringResource(R.string.family_last_sync, syncText)
            else stringResource(R.string.family_waiting_sync),
            color = p.body,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        family.lastSyncMessage?.let { message ->
            Text(message, color = p.accent, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
        GlassButton(
            text = stringResource(
                if (family.isSyncing) R.string.family_syncing else R.string.family_sync_now
            ),
            onClick = onSyncNow,
            prominent = false,
            enabled = !family.isSyncing
        )
        GlassButton(
            text = stringResource(R.string.family_unlink),
            onClick = onUnlink,
            prominent = false,
            icon = Icons.Rounded.LinkOff
        )
    }
    AskParentCard(
        blockedSites = blockedSites,
        requests = family.requests,
        isSending = family.isRequesting,
        onRequestSite = onRequestSite
    )
    if (family.requests.isNotEmpty()) {
        RequestsCard(requests = family.requests)
    }
}

@Composable
private fun AskParentCard(
    blockedSites: List<String>,
    requests: List<SiteRequest>,
    isSending: Boolean,
    onRequestSite: (String, String) -> Unit
) {
    val p = palette
    val context = LocalContext.current
    val dailyLimit = AppRules.parentDailyLimit
    var askedMoreTime by remember { mutableStateOf(false) }
    var domain by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    val templates = listOf("youtube.com", "wikipedia.org", "google.com", "khanacademy.org", "bbc.co.uk")
    // Only one open request per site. A denied or expired request can be sent again.
    val sent = remember(requests) { requests.filter { it.state == "open" }.map { it.domain }.toSet() }
    val openCount = requests.count { it.state == "open" }
    CardGroup(title = stringResource(R.string.family_request_title)) {
        Text(
            stringResource(R.string.family_request_body),
            color = p.body,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold
        )
        if (dailyLimit > 0) {
            GlassButton(
                text = if (askedMoreTime) "Asked for 15 more minutes" else "Ask for 15 more minutes",
                onClick = {
                    FamilyLink.requestMoreTime(context)
                    askedMoreTime = true
                },
                prominent = false,
                enabled = !isSending && !askedMoreTime
            )
            Text(
                "Your daily limit is ${dailyLimit} minutes. A parent can add 15 minutes for today.",
                color = p.body,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
        Text(
            "Common requests",
            color = p.body,
            fontSize = 12.sp,
            fontWeight = FontWeight.Bold
        )
        for (row in templates.chunked(2)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                for (template in row) {
                    TextButton(
                        onClick = { domain = template },
                        enabled = !isSending,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text(template, color = p.accent, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
                if (row.size == 1) Spacer(Modifier.weight(1f))
            }
        }
        if (blockedSites.isNotEmpty()) {
            Text(
                stringResource(R.string.family_request_blocked_sites),
                color = p.body,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
            for (site in blockedSites.take(8)) {
                val alreadyOpen = requests.any { it.domain == site && it.state == "open" }
                TextButton(
                    onClick = { domain = site },
                    enabled = !alreadyOpen && !isSending
                ) {
                    Text(
                        if (alreadyOpen) "$site · ${stringResource(R.string.family_request_open)}" else site,
                        color = if (alreadyOpen) p.body else p.accent,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
        OutlinedTextField(
            value = domain,
            onValueChange = { domain = it.take(253) },
            label = { Text(stringResource(R.string.family_request_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(140) },
            label = { Text(stringResource(R.string.family_request_note)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        if (openCount >= 5) {
            Text(
                stringResource(R.string.family_request_open),
                color = p.orange,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
        GlassButton(
            text = stringResource(
                if (isSending) R.string.family_request_sending else R.string.family_request_send
            ),
            onClick = {
                val clean = domain.trim()
                if (clean.isNotEmpty()) {
                    onRequestSite(clean, note.trim())
                    note = ""
                }
            },
            enabled = !isSending && domain.trim().isNotEmpty() && domain.trim().lowercase() !in sent
        )
    }
}

@Composable
private fun RequestsCard(requests: List<SiteRequest>) {
    val p = palette
    CardGroup(title = stringResource(R.string.family_requests_title)) {
        val now = System.currentTimeMillis()
        for (request in requests.take(10)) {
            val expired = request.state == "expired" ||
                (request.state == "allowed" && request.until != null && request.until in 1 until now)
            val (label, tint) = when {
                expired -> stringResource(R.string.family_request_expired) to p.body
                request.state == "allowed" -> {
                    val until = request.until
                    val text = if (until == null || until <= 0) {
                        stringResource(R.string.family_request_allowed)
                    } else {
                        stringResource(
                            R.string.family_request_allowed_until,
                            DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT).format(Date(until))
                        )
                    }
                    text to p.accent
                }
                request.state == "denied" -> stringResource(R.string.family_request_denied) to p.red
                else -> stringResource(R.string.family_request_open) to p.orange
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(request.domain, color = p.ink, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text(label, color = tint, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
