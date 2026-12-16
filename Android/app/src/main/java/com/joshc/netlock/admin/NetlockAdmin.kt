package com.joshc.netlock.admin

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

/**
 * The receiver Android uses to recognise this app as a device administrator.
 *
 * Netlock asks for the force-lock policy, which [AdminManager.lockPhoneNow]
 * uses. When the phone is set up as a managed device (Device Owner), the same
 * receiver is the handle that [AdminManager] passes to `DevicePolicyManager`
 * for app suspension, uninstall blocking and always-on VPN.
 */
class NetlockAdmin : DeviceAdminReceiver() {

    /** Shown by the system before Device Admin is turned off. */
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        return context.getString(com.joshc.netlock.R.string.admin_disable_warning)
    }
}
