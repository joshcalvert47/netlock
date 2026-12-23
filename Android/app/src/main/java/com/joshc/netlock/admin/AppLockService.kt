package com.joshc.netlock.admin

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import com.joshc.netlock.data.FocusMode
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.MainActivity
import com.joshc.netlock.data.EventLog
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Blocks the apps a parent chose when the phone is not Device Owner. Android
 * does not let an app stop another app from opening without Device Owner, so
 * this checks which app came to the front and sends the phone home instead.
 * It does not read screen content.
 *
 * It also enforces the daily app limits and the schedule from `AppRules`: a
 * limited app is sent home once it has used its minutes for today, and a
 * scheduled app is sent home while the window is open. Window content change
 * events are used only for their package name, so an open app is caught soon
 * after its limit is reached.
 *
 * It also watches the two system Settings screens that turn off protection
 * without a PIN: Device Admin and Accessibility. They are closed and Netlock
 * opens instead, so the change goes through the app PIN. Netlock's own buttons
 * get a short pass after the PIN has been entered.
 */
class AppLockService : AccessibilityService() {

    private var lastBlockedPackage: String? = null
    private var lastBlockedAt = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        _connected.value = true
        Prefs.appLockServiceWanted = true
    }

    override fun onUnbind(intent: Intent?): Boolean {
        _connected.value = false
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        _connected.value = false
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val type = event?.eventType ?: return
        if (type != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            type != AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED
        ) return
        val packageName = event.packageName?.toString() ?: return

        if (packageName == SETTINGS && !AdminManager.isSystemSettingsAllowed()) {
            val label = settingsLabel(event)
            if (label != null) {
                val adminTarget = AdminManager.isAdminActive && isAdminPage(label)
                val accessTarget = AdminManager.isAppLockServiceOn() &&
                    label.contains("accessibility")
                val usageTarget = AdminManager.isAppLockServiceOn() &&
                    (label.contains("usageaccess") || label.contains("usage access"))
                val vpnTarget = Prefs.wanted && isVpnPage(label)
                if (adminTarget || accessTarget || usageTarget || vpnTarget) {
                    if (blockedRecently()) return
                    EventLog.log("admin", "System settings blocked: PIN required")
                    sendHomeAndOpenApp()
                    return
                }
            }
        }

        // Uninstall protection without Device Owner: close the system screens
        // that show Netlock's uninstall or app info. The app label is in the
        // screen text, so other apps' pages stay reachable.
        if ((AdminManager.isUninstallBlocked() || AdminManager.isAdminActive) &&
            !AdminManager.isSystemSettingsAllowed()
        ) {
            val page = if (packageName == SETTINGS) settingsText() else event.text?.joinToString(" ") ?: ""
            val appInfo = packageName == SETTINGS &&
                (page.contains("force stop") || page.contains("app info") || page.contains("uninstall")) &&
                page.contains("netlock", ignoreCase = true)
            val installer = packageName.contains("packageinstaller") &&
                page.contains("netlock", ignoreCase = true)
            if (appInfo || installer) {
                if (!blockedRecently()) {
                    EventLog.log("admin", "Uninstall blocked: PIN required")
                    sendHomeAndOpenApp()
                }
                return
            }
        }

        val overDailyLimit = overParentDailyLimit(packageName)
        val focusBlocked = FocusMode.blocks(this, packageName)
        if (AdminManager.shouldBlock(packageName) || overDailyLimit || focusBlocked) {
            val now = System.currentTimeMillis()
            // A busy app can send many content events a second. Only bounce it
            // once, then at most once a second, so the home action is not spammed.
            if (packageName != lastBlockedPackage || now - lastBlockedAt > 1_000L) {
                lastBlockedPackage = packageName
                lastBlockedAt = now
                performGlobalAction(GLOBAL_ACTION_HOME)
            }
        }
    }

    /** True when the parent's whole-device limit is used up for a normal app. */
    private fun overParentDailyLimit(packageName: String): Boolean {
        if (packageName == SETTINGS || packageName == applicationContext.packageName) return false
        if (packageName == "com.android.systemui" || packageName.contains("launcher")) return false
        val info = try {
            packageManager.getApplicationInfo(packageName, 0)
        } catch (error: Exception) {
            return false
        }
        // Only user apps count; system apps and the dialler stay usable.
        if (info.uid < 10000) return false
        return com.joshc.netlock.data.AppRules.parentDailyLimitReached(this)
    }

    private fun sendHomeAndOpenApp() {
        performGlobalAction(GLOBAL_ACTION_HOME)
        try {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP
                    )
            )
        } catch (error: Exception) {
            // The app is not launchable; going home is still enough to stop it.
        }
    }

    private var lastSettingBlockAt = 0L

    private fun blockedRecently(): Boolean {
        val now = System.currentTimeMillis()
        if (now - lastSettingBlockAt < 1200L) return true
        lastSettingBlockAt = now
        return false
    }

    private fun isAdminPage(label: String): Boolean =
        label.contains("deviceadmin") ||
            label.contains("device admin") ||
            label.contains("device administrator")

    private fun isVpnPage(label: String): Boolean {
        val title = label.trim()
        return title == "vpn" || title.startsWith("vpn ") || title.startsWith("vpn apps") ||
            title.contains(" vpn settings") || title.contains("vpn einstellungen")
    }

    /** First texts on the active Settings page, including the page title. */
    private fun settingsText(): String {
        val root = rootInActiveWindow ?: return ""
        val out = ArrayList<String>()
        fun walk(node: AccessibilityNodeInfo?, depth: Int) {
            if (node == null || depth > 30 || out.size >= 80) return
            node.text?.toString()?.trim()?.let { if (it.isNotEmpty()) out.add(it) }
            node.contentDescription?.toString()?.trim()?.let { if (it.isNotEmpty()) out.add(it) }
            for (i in 0 until node.childCount) walk(node.getChild(i), depth + 1)
        }
        walk(root, 0)
        return out.joinToString(" ")
    }

    /** Null when this event is not about a Settings page title. */
    private fun settingsLabel(event: AccessibilityEvent): String? {
        val parts = ArrayList<String>()
        event.text?.forEach { parts.add(it.toString()) }
        event.contentDescription?.let { parts.add(it.toString()) }
        val eventText = parts.joinToString(" ").trim()
        val page = settingsText()
        // Settings uses SubSettings for most pages. The page title is the first
        // text in the window; do not combine all row text, because a parent page
        // that only shows a "Device admin" row must stay open.
        val title = if (page.isNotEmpty()) page.take(120) else eventText.take(120)
        return if (title.isEmpty()) null else title.lowercase()
    }

    override fun onInterrupt() = Unit


    companion object {
        private const val SETTINGS = "com.android.settings"
        private val _connected = MutableStateFlow(false)

        /** True while Android keeps this service bound and running. */
        val connected: StateFlow<Boolean> = _connected
    }
}
