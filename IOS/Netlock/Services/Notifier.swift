import Foundation
import UserNotifications

/// Local notifications only: no push server, no account. This is how a parent
/// finds out that filtering stopped while the app was closed, instead of having
/// to open Netlock and read the tamper log to notice.
enum Notifier {
    private static let center = UNUserNotificationCenter.current()

    /// Asks once. iOS ignores repeat requests, so calling it on every refresh is
    /// harmless and means the prompt still appears for someone who upgraded.
    static func requestAuthorization() {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    static func post(title: String, body: String) {
        center.getNotificationSettings { settings in
            // Never queue one that cannot be delivered: an undelivered request
            // would still count as a notification the app tried to send.
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
            else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}
