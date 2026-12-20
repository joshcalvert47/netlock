import UIKit
import UserNotifications

/// Remote push for the family link on the child phone.
///
/// iOS hands the app an APNs device token here. The token goes to the family
/// Worker, which sends a push when a parent changes settings or answers a site
/// request. The push only says "something changed": the settings are still
/// pulled from the server, so a missed push never breaks the link.
@MainActor
final class FamilyPush: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let shared = FamilyPush()

    /// Must be called before launch finishes so taps and tokens reach us.
    func setup() {
        UNUserNotificationCenter.current().delegate = self
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let family = FamilyLinkController.shared
        if family.linked {
            family.registerForPushIfPossible()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        FamilyLinkController.shared.registerPushToken(hex)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // No push token (simulator, no network). The app keeps polling.
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        if let kind = info["kind"] as? String {
            if kind == "request-answer" {
                FamilyLinkController.shared.handleRequestAnswer(
                    title: notification.request.content.title,
                    body: notification.request.content.body
                )
            } else {
                FamilyLinkController.shared.handlePush()
            }
            return [.banner, .list, .sound]
        }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        if let kind = info["kind"] as? String {
            if kind == "request-answer" {
                FamilyLinkController.shared.handleRequestAnswer(
                    title: response.notification.request.content.title,
                    body: response.notification.request.content.body
                )
            } else {
                FamilyLinkController.shared.handlePush()
            }
        }
    }
}
