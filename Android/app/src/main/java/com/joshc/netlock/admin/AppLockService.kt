package com.joshc.netlock.admin

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.accessibility.AccessibilityEvent
import com.joshc.netlock.MainActivity
import com.joshc.netlock.data.EventLog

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

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val type = event?.eventType ?: return
        if (type != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            type != AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED
        ) return
        val packageName = event.packageName?.toString() ?: return

        if (type == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            packageName == SETTINGS && !AdminManager.isOwner
        ) {
            val screen = event.className?.toString() ?: ""
            val adminTarget = AdminManager.isAdminActive && screen.contains("DeviceAdmin")
            val accessTarget = AdminManager.isAppLockServiceOn() && screen.contains("Accessibility")
            val usageTarget = AdminManager.isAppLockServiceOn() && screen.contains("UsageAccess")
            if ((adminTarget || accessTarget || usageTarget) && !AdminManager.isSystemSettingsAllowed()) {
                EventLog.log("admin", "System settings blocked: PIN required")
                sendHomeAndOpenApp()
                return
            }
        }

        // Uninstall protection without Device Owner: close the system screens
        // that show Netlock's uninstall or app info. The app label is in the
        // screen text, so other apps' pages stay reachable.
        if (AdminManager.isUninstallBlocked() && !AdminManager.isSystemSettingsAllowed()) {
            val screen = event.className?.toString() ?: ""
            val text = event.text?.joinToString(" ") ?: ""
            val appInfo = packageName == SETTINGS &&
                (screen.contains("InstalledAppDetails") || screen.contains("AppInfo"))
            val installer = packageName.contains("packageinstaller")
            if ((appInfo || installer) && text.contains("Netlock", ignoreCase = true)) {
                EventLog.log("admin", "Uninstall blocked: PIN required")
                sendHomeAndOpenApp()
                return
            }
        }

        if (AdminManager.shouldBlock(packageName)) {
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

    override fun onInterrupt() = Unit

    private companion object {
        const val SETTINGS = "com.android.settings"
    }
}
