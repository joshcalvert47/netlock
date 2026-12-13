package com.joshc.netlock.admin

import android.app.admin.DeviceAdminReceiver

/**
 * The receiver Android uses to recognise this app as a device administrator.
 *
 * Netlock only asks for the force-lock policy, which [AdminManager.lockPhoneNow]
 * uses. When the phone is set up as a managed device (Device Owner), the same
 * receiver is the handle that [AdminManager] passes to `DevicePolicyManager`
 * for app suspension, uninstall blocking and always-on VPN.
 */
class NetlockAdmin : DeviceAdminReceiver()
