import UserNotifications

/// Local notifications for the parent phone. No push server is needed: the app
/// posts a notification when a refresh finds something new from a child phone.
enum ParentNotifier {
    private static let center = UNUserNotificationCenter.current()

    /// Asks once. iOS ignores repeat requests, so calling it on every refresh is
    /// harmless and means the prompt still appears for someone who upgraded.
    static func requestAuthorization() {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    static func post(title: String, body: String) {
        center.getNotificationSettings { settings in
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
