package com.joshc.netlock.admin

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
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
    private const val KEY_UNINSTALL = "adminUninstallBlocked"
    private const val KEY_ALWAYS_ON = "adminAlwaysOn"

    private var context: Context? = null
    private var prefs: SharedPreferences? = null

    fun init(context: Context) {
        this.context = context.applicationContext
        prefs = context.getSharedPreferences("netlock", Context.MODE_PRIVATE)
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

    /** The admin component, or null when the app is not the owner. */
    private fun admin(): ComponentName? {
        val app = context ?: return null
        return ComponentName(app, NetlockAdmin::class.java)
    }

    private fun manager(): DevicePolicyManager? {
        val app = context ?: return null
        return app.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
    }

    /**
     * Suspends the apps in [packages] and lifts the suspension on any app that
     * was suspended before and is no longer on the list.
     */
    fun lockApps(packages: List<String>) {
        val previous = lockedApps()
        val added = packages.filter { it !in previous }
        val removed = previous.filter { it !in packages }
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

        save(KEY_LOCKED, JSONArray(packages).toString())
    }

    fun lockedApps(): List<String> {
        val raw = prefs?.getString(KEY_LOCKED, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            buildList {
                for (index in 0 until array.length()) {
                    array.optString(index).takeIf { it.isNotEmpty() }?.let(::add)
                }
            }
        } catch (error: Exception) {
            emptyList()
        }
    }

    /** Blocks the uninstall button for Netlock itself. */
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

    fun isUninstallBlocked(): Boolean = prefs?.getBoolean(KEY_UNINSTALL, false) ?: false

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
        if (!isOwner || deviceManager == null) return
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
        prefs?.edit()?.putString(key, value)?.apply()
    }
}
