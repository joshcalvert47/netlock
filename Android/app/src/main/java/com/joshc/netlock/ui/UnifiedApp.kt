package com.joshc.netlock.ui

import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.People
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.NotificationManagerCompat
import com.joshc.netlock.R
import com.joshc.netlock.admin.AdminManager
import com.joshc.netlock.admin.AppLockService
import com.joshc.netlock.data.Allowlist
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.EventLog
import com.joshc.netlock.data.Keywords
import com.joshc.netlock.data.PinStore
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Schedule
import com.joshc.netlock.data.Sites
import com.joshc.netlock.data.Stats
import com.joshc.netlock.family.FamilyLink
import com.joshc.netlock.parent.ParentApp
import com.joshc.netlock.parent.ParentModel
import com.joshc.netlock.parent.ParentOwnProtection
import com.joshc.netlock.vm.MainViewModel
import com.joshc.netlock.vpn.FilterState
import com.joshc.netlock.vpn.FilterVpnService

/** App mode and parent self-protection choices for the single unified app. */
object UnifiedPrefs {
    private const val NAME = "netlock_unified"
    private const val KEY_MODE = "mode"
    private const val KEY_PARENT_ONBOARDED = "parentOnboarded"
    private const val KEY_PROTECT_THIS_PHONE = "protectThisPhone"

    private fun prefs(context: Context) = context.getSharedPreferences(NAME, Context.MODE_PRIVATE)

    fun mode(context: Context): String? = prefs(context).getString(KEY_MODE, null)

    fun setMode(context: Context, value: String) {
        prefs(context).edit().putString(KEY_MODE, value).apply()
    }

    fun parentOnboarded(context: Context): Boolean = prefs(context).getBoolean(KEY_PARENT_ONBOARDED, false)

    fun setParentOnboarded(context: Context, value: Boolean) {
        prefs(context).edit().putBoolean(KEY_PARENT_ONBOARDED, value).apply()
    }

    fun protectThisPhone(context: Context): Boolean = prefs(context).getBoolean(KEY_PROTECT_THIS_PHONE, false)

    fun setProtectThisPhone(context: Context, value: Boolean) {
        prefs(context).edit().putBoolean(KEY_PROTECT_THIS_PHONE, value).apply()
    }

    fun clear(context: Context) {
        prefs(context).edit().clear().apply()
    }
}

/** Removes every local Netlock setting on this phone and returns to the mode choice. */
private fun resetLocalData(context: Context, childModel: MainViewModel, parentModel: ParentModel) {
    val app = context.applicationContext
    FilterVpnService.stop(app)
    try {
        app.stopService(Intent(app, AppLockService::class.java))
    } catch (_: Exception) {
        // The app lock service was not running.
    }
    FilterState.reset()
    NotificationManagerCompat.from(app).cancelAll()

    app.getSharedPreferences("netlock", Context.MODE_PRIVATE).edit().clear().apply()
    app.getSharedPreferences("netlock_parent", Context.MODE_PRIVATE).edit().clear().apply()
    UnifiedPrefs.clear(app)

    // Re-read the now-empty stores so no old setting stays in memory.
    Prefs.init(app)
    Sites.init(app)
    Allowlist.init(app)
    Keywords.init(app)
    PinStore.init(app)
    EventLog.init(app)
    Stats.init(app)
    Schedule.init(app)
    AppRules.init(app)
    AdminManager.init(app)
    FilterState.init(app)
    FamilyLink.resetLocal(app)

    childModel.resetLocalState()
    parentModel.resetLocalState()
}

@Composable
fun UnifiedApp(
    childModel: MainViewModel,
    parentModel: ParentModel,
    onTurnOn: () -> Unit,
    onResume: () -> Unit
) {
    val context = LocalContext.current
    var mode by remember { mutableStateOf(UnifiedPrefs.mode(context)) }
    var parentOnboarded by remember { mutableStateOf(UnifiedPrefs.parentOnboarded(context)) }
    var protectPhone by remember { mutableStateOf(UnifiedPrefs.protectThisPhone(context)) }

    NetlockTheme {
        when (mode) {
            null -> ModeChoiceScreen(
                onChild = {
                    UnifiedPrefs.setMode(context, "child")
                    mode = "child"
                },
                onParent = {
                    UnifiedPrefs.setMode(context, "parent")
                    mode = "parent"
                }
            )

            "child" -> NetlockApp(
                model = childModel,
                onTurnOn = onTurnOn,
                onResume = onResume,
                onSwitchMode = {
                    UnifiedPrefs.setMode(context, "parent")
                    UnifiedPrefs.setParentOnboarded(context, true)
                    parentOnboarded = true
                    mode = "parent"
                }
            )

            else -> {
                if (!parentOnboarded) {
                    ParentOnboardingScreen(
                        protectPhone = protectPhone,
                        onProtectPhone = {
                            protectPhone = it
                            UnifiedPrefs.setProtectThisPhone(context, it)
                        },
                        onContinue = {
                            UnifiedPrefs.setParentOnboarded(context, true)
                            parentOnboarded = true
                        }
                    )
                } else {
                    ParentApp(
                        model = parentModel,
                        protectPhone = protectPhone,
                        startOnProtection = protectPhone && !Prefs.onboardingDone,
                        onProtectPhoneChange = { on ->
                            protectPhone = on
                            UnifiedPrefs.setProtectThisPhone(context, on)
                            if (!on) FilterVpnService.stop(context)
                        },
                        onResetPhone = {
                            resetLocalData(context, childModel, parentModel)
                            mode = null
                            parentOnboarded = false
                            protectPhone = false
                        },
                        onSwitchToChild = {
                            UnifiedPrefs.setMode(context, "child")
                            mode = "child"
                        },
                        phoneProtectionContent = {
                            ParentOwnProtection(
                                model = childModel,
                                onTurnOn = onTurnOn,
                                onResume = onResume
                            )
                        }
                    )
                }
            }
        }

    }
}

@Composable
private fun ModeChoiceScreen(onChild: () -> Unit, onParent: () -> Unit) {
    val p = palette
    NetlockBackdrop {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Column(
                modifier = Modifier.widthIn(max = 560.dp).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Spacer(Modifier.height(12.dp))
                Text(
                    stringResource(R.string.mode_choose_title),
                    color = p.ink,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    stringResource(R.string.mode_choose_sub),
                    color = p.body,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold
                )
                ModeCard(
                    symbol = Icons.Rounded.People,
                    title = stringResource(R.string.mode_child),
                    detail = stringResource(R.string.mode_child_desc),
                    onClick = onChild
                )
                ModeCard(
                    symbol = Icons.Rounded.Security,
                    title = stringResource(R.string.mode_parent),
                    detail = stringResource(R.string.mode_parent_desc),
                    onClick = onParent
                )
            }
        }
    }
}

@Composable
private fun ModeCard(symbol: androidx.compose.ui.graphics.vector.ImageVector, title: String, detail: String, onClick: () -> Unit) {
    val p = palette
    SectionCard(modifier = Modifier.pressable(onClick = onClick)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            SymbolTile(symbol)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(title, color = p.ink, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text(detail, color = p.body, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun ParentOnboardingScreen(
    protectPhone: Boolean,
    onProtectPhone: (Boolean) -> Unit,
    onContinue: () -> Unit
) {
    val p = palette
    val context = LocalContext.current
    var notificationsOn by remember {
        mutableStateOf(NotificationManagerCompat.from(context).areNotificationsEnabled())
    }
    NetlockBackdrop {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Column(
                modifier = Modifier.widthIn(max = 560.dp).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(20.dp)
            ) {
                Text(
                    stringResource(R.string.parent_setup_title),
                    color = p.ink,
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(horizontal = 4.dp)
                )

                CardGroup(title = stringResource(R.string.parent_setup_notifications)) {
                    NoticeCard(
                        symbol = Icons.Rounded.PhoneAndroid,
                        title = if (notificationsOn) "Notifications are on" else "Notifications are off",
                        message = stringResource(R.string.parent_setup_notifications),
                        tint = if (notificationsOn) p.accent else p.red
                    )
                    if (!notificationsOn) {
                        GlassButton(
                            text = stringResource(R.string.parent_setup_open_settings),
                            onClick = {
                                notificationsOn = NotificationManagerCompat.from(context).areNotificationsEnabled()
                                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                context.startActivity(intent)
                            },
                            prominent = false
                        )
                    }
                }

                CardGroup(title = stringResource(R.string.parent_setup_link)) {
                    CardToggle(
                        symbol = Icons.Rounded.Security,
                        title = stringResource(R.string.parent_setup_protect),
                        subtitle = stringResource(R.string.parent_setup_protect_desc),
                        isOn = protectPhone,
                        onChange = onProtectPhone
                    )
                    NoticeCard(
                        symbol = Icons.Rounded.PhoneAndroid,
                        title = stringResource(R.string.parent_setup_link),
                        message = stringResource(R.string.parent_setup_link_desc),
                        tint = p.accent
                    )
                }

                GlassButton(
                    text = stringResource(R.string.parent_setup_continue),
                    onClick = onContinue
                )
            }
        }
    }
}

