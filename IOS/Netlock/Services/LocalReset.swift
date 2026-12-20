import Foundation
import UIKit
import UserNotifications

extension Notification.Name {
    /// Posted after a factory reset clears this phone's local data.
    static let netlockLocalReset = Notification.Name("netlock.localReset")
}

/// Clears everything Netlock keeps on this phone and returns the app to the
/// mode choice screen. Server family data and linked child phones are untouched.
@MainActor
enum LocalReset {
    static func run(model: ProtectionModel, parent: ParentModel) async {
        // Forget the links locally first so filter changes do not report to a
        // parent phone while we tear protection down.
        parent.disconnect()
        model.family.forgetLocalLink()

        // Stop the tunnel and turn off the local filters before wiping storage.
        await model.setFilterVPN(false)
        model.setSkinFilter(false)
        await model.setAdultFilter(false)
        await model.setAppsLocked(false)
        await model.setBrowsersLocked(false)

        // Remove the PIN, its fallback copy and authenticator recovery.
        PINStore.shared.remove()
        PINStore.shared.clearRecovery()

        // Clear the app group (widgets, events, limits, shared filter state).
        let group = UserDefaults(suiteName: NetlockShared.appGroupID)
        group?.removePersistentDomain(forName: NetlockShared.appGroupID)

        // Clear the standard defaults: app mode, onboarding flags, protection
        // choices, child settings, parent cache, seen event ids and PIN backup.
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        UserDefaults.standard.removeObject(forKey: "pinRecordBackup")
        UserDefaults.standard.removeObject(forKey: "pinFailedAttempts")
        UserDefaults.standard.removeObject(forKey: "pinLockoutUntil")
        UserDefaults.standard.removeObject(forKey: "pinLockoutLevel")

        // Reset the in-memory protection state so choosing Child again starts
        // from a clean, unconfigured phone.
        model.resetLocalState()

        // Clear delivered notifications from this phone.
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()

        NotificationCenter.default.post(name: .netlockLocalReset, object: nil)
    }
}
