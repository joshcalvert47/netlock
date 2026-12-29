package com.joshc.netlock.admin

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.view.accessibility.AccessibilityManager
import android.os.Build
import android.os.UserManager
import android.provider.Settings
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.EventLog
import org.json.JSONArray

/**
 * Device Owner features: suspend chosen apps, block uninstall, keep the filter
 * always on, and lock the phone on demand.
 *
 * Every call is a no-op unless this app is the Device Owner, because Android
 * throws `SecurityException` for each of these APIs otherwise. The app must
 * still work as a normal filter on a phone that is not managed.
 */
object AdminManager {
    data class ManagedApp(val packageName: String, val label: String)

    private const val KEY_LOCKED = "adminLockedApps"
    private const val KEY_SELECTED = "adminSelectedApps"
    private const val KEY_APPS_LOCKED = "adminAppsLocked"
    private const val KEY_UNINSTALL = "adminUninstallBlocked"
    private const val KEY_ALWAYS_ON = "adminAlwaysOn"
    private const val KEY_PARENT_APPS = "adminParentBlockedApps"
    private const val KEY_PARENT_DISMISSED = "adminParentDismissedApps"
    private const val KEY_PARENT_PAUSED = "adminParentPaused"
    private const val KEY_INSTALLS = "adminInstallsBlocked"
    private const val KEY_APPS_UNINSTALL = "adminAppsUninstallBlocked"
    private const val KEY_APPS_UNINSTALL_DONE = "adminAppsUninstallBlockedPackages"

    private var context: Context? = null
    private var prefs: SharedPreferences? = null

    /** Parsed package lists, so the app lock service does not parse JSON on every event. */
    private val listCache = HashMap<String, List<String>>()

    /** The one Settings page Netlock itself opens after the PIN. */
    enum class SettingsPass { ALL, ADMIN, ACCESSIBILITY, USAGE, VPN, NOTIFICATIONS, BATTERY, APP_INFO }

    @Volatile
    private var settingsPass: SettingsPass? = null
    @Volatile
    private var settingsGraceUntil = 0L
    @Volatile
    private var settingsBlockedAt = 0L

    /** Lets only this one Settings page stay open for 2 minutes. */
    fun allowSystemSettings(pass: SettingsPass) {
        settingsPass = pass
        settingsGraceUntil = System.currentTimeMillis() + 120_000L
    }

    /** After the parent PIN: lets every protected Settings page open for a short time. */
    fun allowAllSystemSettings(seconds: Int = 120) {
        settingsPass = SettingsPass.ALL
        settingsGraceUntil = System.currentTimeMillis() + seconds * 1_000L
        EventLog.log("admin", "System settings allowed for $seconds seconds")
    }

    /** True only for the Settings page Netlock itself opened, or any page after the PIN. */
    fun isSystemSettingsAllowed(pass: SettingsPass): Boolean =
        System.currentTimeMillis() < settingsGraceUntil &&
            (settingsPass == pass || settingsPass == SettingsPass.ALL)

    /** Remembers that a Settings page was closed, so the app can ask for the PIN. */
    fun noteSettingsBlocked() {
        settingsBlockedAt = System.currentTimeMillis()
    }

    /** True once after a Settings page was closed. */
    fun consumeSettingsBlocked(): Boolean {
        if (settingsBlockedAt == 0L) return false
        settingsBlockedAt = 0L
        return true
    }

    fun init(context: Context) {
        this.context = context.applicationContext
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
        listCache.clear()
    }

    val isOwner: Boolean
        get() {
            val manager = manager() ?: return false
            val app = context ?: return false
            return try {
                manager.isDeviceOwnerApp(app.packageName)
            } catch (error: Exception) {
                false
            }
        }

    /** True when Netlock is active as a normal Device Admin. */
    val isAdminActive: Boolean
        get() {
            val deviceManager = manager() ?: return false
            val component = admin() ?: return false
            return try {
                deviceManager.isAdminActive(component)
            } catch (error: Exception) {
                false
            }
        }

    /** True when the accessibility service is switched on in system settings. */
    fun isAppLockServiceOn(): Boolean {
        val app = context ?: return false
        val component = ComponentName(app, AppLockService::class.java)
        // Ask the system which accessibility services are on. This works on
        // phones that store the setting text in a different format.
        val listed = try {
            app.getSystemService(AccessibilityManager::class.java)
                ?.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
        } catch (error: Exception) {
            null
        }
        if (listed?.any { info ->
                val service = info.resolveInfo?.serviceInfo ?: return@any false
                service.packageName == component.packageName &&
                    ComponentName(service.packageName, service.name) == component
            } == true) return true
        // Fallback: read the enabled services setting.
        val enabled = try {
            Settings.Secure.getString(app.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
        } catch (error: Exception) {
            null
        } ?: return false
        return enabled.split(':').any { raw ->
            val parsed = ComponentName.unflattenFromString(raw.trim()) ?: return@any false
            parsed.packageName == component.packageName &&
                (parsed.className == component.className ||
                    component.className.endsWith("." + parsed.className))
        }
    }

    /** True when the accessibility service is enabled and bound by Android. */
    fun isAppLockServiceWorking(): Boolean =
        isAppLockServiceOn() && AppLockService.connected.value

    /** True when apps can be locked: as Device Owner, or through the service. */
    fun canLockApps(): Boolean = isOwner || isAppLockServiceWorking()

    /** True when the service should send the phone home for this app. */
    fun shouldBlock(packageName: String): Boolean {
        val app = context ?: return false
        if (packageName == app.packageName) return false
        // Apps blocked by the parent phone stay blocked until the parent lifts them.
        if (!parentRestrictionsPaused() && packageName in effectiveParentBlockedApps()) return true
        // Device Owner suspends the picked apps instead of bouncing them.
        if (!isOwner && appsLocked() && packageName in selectedApps()) return true
        return AppRules.blocked(app, packageName)
    }

    /** Package names the parent phone chose to block. */
    fun parentBlockedApps(): List<String> = readList(KEY_PARENT_APPS)

    /** Parent-chosen apps unlocked on this phone with the parent PIN. */
    fun dismissedParentBlockedApps(): List<String> = readList(KEY_PARENT_DISMISSED)

    /** Parent-chosen apps that are still blocked now. */
    fun effectiveParentBlockedApps(): List<String> {
        val dismissed = dismissedParentBlockedApps().toSet()
        return parentBlockedApps().filter { it !in dismissed }
    }

    /** Replaces the parent's blocked apps and applies the change. */
    fun setParentBlockedApps(packages: List<String>) {
        save(KEY_PARENT_APPS, JSONArray(packages.distinct()).toString())
        syncLock()
    }

    /** Keeps the given parent-chosen apps off until the parent changes the list. */
    fun dismissParentBlockedApps(packages: List<String>) {
        if (packages.isEmpty()) return
        val next = (dismissedParentBlockedApps() + packages).distinct()
        save(KEY_PARENT_DISMISSED, JSONArray(next).toString())
        syncLock()
    }

    /** Drops the child unlock, so the parent list applies again. */
    fun clearDismissedParentBlockedApps() {
        if (dismissedParentBlockedApps().isEmpty()) return
        save(KEY_PARENT_DISMISSED, "[]")
        syncLock()
    }

    /** True while the parent phone paused its restrictions. */
    fun parentRestrictionsPaused(): Boolean =
        prefs?.getBoolean(KEY_PARENT_PAUSED, false) ?: false

    fun setParentRestrictionsPaused(paused: Boolean) {
        prefs?.edit()?.putBoolean(KEY_PARENT_PAUSED, paused)?.apply()
        syncLock()
    }

    /** Turns off Device Admin. The app asks for the PIN before it calls this. */
    fun deactivateAdmin() {
        val deviceManager = manager() ?: return
        val component = admin() ?: return
        try {
            deviceManager.removeActiveAdmin(component)
        } catch (error: Exception) {
            // Device Owner or an already inactive admin.
        }
        // Without Device Owner or Device Admin, uninstall protection is gone.
        if (!isOwner) {
            prefs?.edit()?.putBoolean(KEY_UNINSTALL, false)?.apply()
        }
    }

    fun adminActivationIntent(): Intent? {
        val app = context ?: return null
        val component = admin() ?: return null
        return Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
            .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, component)
            .putExtra(
                DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                app.getString(com.joshc.netlock.R.string.admin_explanation)
            )
    }

    fun accessibilitySettingsIntent(): Intent =
        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)

    /** Opens this app's info page, where Android 13+ hides "Allow restricted settings". */
    fun appDetailsIntent(): Intent? {
        val app = context ?: return null
        return Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.parse("package:${app.packageName}")
        )
    }

    /**
     * True when Android may hide the Accessibility switch behind "Allow
     * restricted settings". Android 13 and newer does this for apps that were
     * not installed from the Play Store.
     */
    fun needsRestrictedSettingsUnlock(): Boolean {
        if (Build.VERSION.SDK_INT < 33) return false
        val app = context ?: return false
        val installer = try {
            if (Build.VERSION.SDK_INT >= 30) {
                app.packageManager.getInstallSourceInfo(app.packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                app.packageManager.getInstallerPackageName(app.packageName)
            }
        } catch (error: Exception) {
            null
        }
        // Only the Play Store and a preinstalled app skip the restriction.
        return installer != null &&
            installer != "com.android.vending" &&
            installer != "com.google.android.feedback"
    }

    /** The admin component, or null when the app is not the owner. */
    private fun admin(): ComponentName? {
        val app = context ?: return null
        return ComponentName(app, NetlockAdmin::class.java)
    }

    private fun manager(): DevicePolicyManager? {
        val app = context ?: return null
        return app.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
    }

    /** The apps the parent picked. */
    fun selectedApps(): List<String> = readList(KEY_SELECTED)

    /** Apps currently suspended by the system. */
    fun lockedApps(): List<String> = readList(KEY_LOCKED)

    fun appsLocked(): Boolean = prefs?.getBoolean(KEY_APPS_LOCKED, false) ?: false

    /** Changes which apps are picked and applies it when locking is on. */
    fun setSelectedApps(packages: List<String>) {
        save(KEY_SELECTED, JSONArray(packages).toString())
        syncLock()
    }

    /** Turns the lock on or off, suspending or releasing the picked apps. */
    fun setAppsLocked(enabled: Boolean) {
        prefs?.edit()?.putBoolean(KEY_APPS_LOCKED, enabled)?.apply()
        syncLock()
    }

    /**
     * Suspends the picked apps while locking is on, and lifts the suspension on
     * any app that is no longer meant to be locked.
     */
    private fun syncLock() {
        val local = if (appsLocked()) selectedApps() else emptyList()
        val parent = if (!parentRestrictionsPaused()) effectiveParentBlockedApps() else emptyList()
        val active = (local + parent).distinct()
        val previous = lockedApps()
        val added = active.filter { it !in previous }
        val removed = previous.filter { it !in active }
        val owner = isOwner
        val deviceManager = manager()
        val component = admin()

        if (owner && deviceManager != null && component != null) {
            try {
                if (added.isNotEmpty()) {
                    deviceManager.setPackagesSuspended(component, added.toTypedArray(), true)
                }
                if (removed.isNotEmpty()) {
                    deviceManager.setPackagesSuspended(component, removed.toTypedArray(), false)
                }
            } catch (error: Exception) {
                // A system app, or an app that cannot be suspended, fails here.
                // The rest of the list still applies, so keep going.
            }
        }

        save(KEY_LOCKED, JSONArray(active).toString())
    }

    private fun readList(key: String): List<String> {
        listCache[key]?.let { return it }
        val raw = prefs?.getString(key, null) ?: return emptyList()
        val parsed = try {
            val array = JSONArray(raw)
            buildList {
                for (index in 0 until array.length()) {
                    array.optString(index).takeIf { it.isNotEmpty() }?.let(::add)
                }
            }
        } catch (error: Exception) {
            emptyList()
        }
        listCache[key] = parsed
        return parsed
    }

    /**
     * Blocks the uninstall of Netlock itself. As Device Owner the system
     * refuses the uninstall. As Device Admin the uninstall is refused until
     * the admin is turned off, and that needs the PIN through the app lock
     * service, which closes the system screen.
     */
    fun setUninstallBlocked(blocked: Boolean) {
        val deviceManager = manager()
        val component = admin()
        val app = context
        if (isOwner && deviceManager != null && component != null && app != null) {
            try {
                deviceManager.setUninstallBlocked(component, app.packageName, blocked)
            } catch (error: Exception) {
                // Ignore: the switch stays off and the README says why.
            }
        }
        prefs?.edit()?.putBoolean(KEY_UNINSTALL, blocked)?.apply()
    }

    fun isUninstallBlocked(): Boolean {
        val wanted = prefs?.getBoolean(KEY_UNINSTALL, false) ?: false
        if (!wanted) return false
        return isOwner || isAdminActive
    }

    /**
     * Stops new app installs. Only Device Owner can do this. On a normal phone
     * the switch stays stored, and the UI says why it has no effect.
     */
    fun setInstallsBlocked(blocked: Boolean) {
        val deviceManager = manager()
        val component = admin()
        val app = context
        if (isOwner && deviceManager != null && component != null && app != null) {
            try {
                if (blocked) {
                    deviceManager.addUserRestriction(component, UserManager.DISALLOW_INSTALL_APPS)
                } else {
                    deviceManager.clearUserRestriction(component, UserManager.DISALLOW_INSTALL_APPS)
                }
            } catch (error: Exception) {
                // Not supported by this phone; the stored flag stays as asked.
            }
        }
        prefs?.edit()?.putBoolean(KEY_INSTALLS, blocked)?.apply()
    }

    fun isInstallsBlocked(): Boolean = prefs?.getBoolean(KEY_INSTALLS, false) ?: false

    /**
     * Blocks uninstalling every other app on the phone. Only Device Owner can
     * do this. On a normal phone the switch stays stored, and the UI says why
     * it has no effect.
     */
    fun setAppsUninstallBlocked(blocked: Boolean) {
        prefs?.edit()?.putBoolean(KEY_APPS_UNINSTALL, blocked)?.apply()
        syncAppsUninstallBlock()
    }

    fun isAppsUninstallBlocked(): Boolean = prefs?.getBoolean(KEY_APPS_UNINSTALL, false) ?: false

    /** Applies the uninstall block to the launchable apps, or clears it. */
    fun syncAppsUninstallBlock() {
        val wanted = isAppsUninstallBlocked()
        val previous = readList(KEY_APPS_UNINSTALL_DONE)
        if (!wanted && previous.isEmpty()) return
        val deviceManager = manager()
        val component = admin()
        val app = context
        if (!isOwner || deviceManager == null || component == null || app == null) return
        val desired = if (wanted) {
            launchableApps().map { it.packageName }.filter { it != app.packageName }
        } else {
            emptyList()
        }
        for (pkg in previous.filter { it !in desired }) {
            try {
                deviceManager.setUninstallBlocked(component, pkg, false)
            } catch (error: Exception) {
                // A package that is gone or cannot be blocked.
            }
        }
        for (pkg in desired.filter { it !in previous }) {
            try {
                deviceManager.setUninstallBlocked(component, pkg, true)
            } catch (error: Exception) {
                // A system app that cannot be blocked.
            }
        }
        save(KEY_APPS_UNINSTALL_DONE, JSONArray(desired).toString())
    }

    /**
     * Makes Netlock the always-on VPN. Lockdown is left off on purpose: the
     * tunnel routes only the resolver's address, so lockdown would stop all
     * other traffic while the tunnel is up.
     */
    fun setAlwaysOn(enabled: Boolean) {
        val deviceManager = manager()
        val component = admin()
        val app = context
        if (isOwner && deviceManager != null && component != null && app != null) {
            try {
                deviceManager.setAlwaysOnVpnPackage(
                    component,
                    if (enabled) app.packageName else null,
                    false
                )
            } catch (error: Exception) {
                // Not supported by this phone, or the VPN service is not ready.
            }
        }
        prefs?.edit()?.putBoolean(KEY_ALWAYS_ON, enabled)?.apply()
    }

    fun isAlwaysOn(): Boolean = prefs?.getBoolean(KEY_ALWAYS_ON, false) ?: false

    /** Locks the screen. Needs the force-lock policy, which the app declares. */
    fun lockPhoneNow() {
        val deviceManager = manager()
        if ((!isOwner && !isAdminActive) || deviceManager == null) return
        try {
            deviceManager.lockNow()
        } catch (error: Exception) {
            // The admin was not active, so nothing happens.
        }
    }

    /**
     * Apps with a launcher icon, which is what a parent recognises. No
     * QUERY_ALL_PACKAGES permission is needed: the manifest declares a queries
     * element for MAIN/LAUNCHER intents.
     */
    fun launchableApps(): List<ManagedApp> {
        val app = context ?: return emptyList()
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = try {
            app.packageManager.queryIntentActivities(intent, 0)
        } catch (error: Exception) {
            emptyList()
        }

        return resolved
            .filter { it.activityInfo.packageName != app.packageName }
            .distinctBy { it.activityInfo.packageName }
            .map { info ->
                ManagedApp(
                    packageName = info.activityInfo.packageName,
                    label = info.loadLabel(app.packageManager).toString()
                )
            }
            .sortedBy { it.label.lowercase() }
    }

    private fun save(key: String, value: String) {
        listCache.remove(key)
        prefs?.edit()?.putString(key, value)?.apply()
    }

}
