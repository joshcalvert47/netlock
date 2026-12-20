import UIKit
import UserNotifications

/// Remote push (APNs) for the parent phone. iOS hands the app a device token
/// after it asks the system for one; the app sends that token to the family
/// Worker, and the Worker sends alerts for new child events.
@MainActor
enum ParentPush {
    private static let tokenKey = "parentPushToken"

    /// The APNs device token as a hex string, kept across launches so the app
    /// can register it again after the parent token changes.
    static var deviceToken: String? {
        UserDefaults.standard.string(forKey: tokenKey)
    }

    /// Called with the new token. The model registers it with the server.
    static var onToken: ((String) -> Void)?

    static func register() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    static func didRegister(token: String) {
        UserDefaults.standard.set(token, forKey: tokenKey)
        onToken?(token)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: tokenKey)
    }
}

