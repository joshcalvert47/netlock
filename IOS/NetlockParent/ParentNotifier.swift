import UserNotifications

/// A child request from a notification or a row that should open the child's
/// settings page. The view reads and clears it.
@MainActor
enum ParentRoute {
    static var pendingChildId: String?
    static var pendingAcceptEventId: String?
}

/// Where a notification tap or its Accept button should take the parent.
extension Notification.Name {
    static let parentOpenChild = Notification.Name("parentOpenChild")
}

/// Local notifications for the parent phone. No push server is needed: the app
/// posts a notification when a refresh finds something new from a child phone.
enum ParentNotifier {
    static let requestCategory = "NETLOCK_REQUEST"

    private static let center = UNUserNotificationCenter.current()
    private static let delegate = ParentNotificationDelegate()

    /// Must be called before the app finishes launching so notifications show
    /// while the app is open and taps reach the delegate.
    static func setup() {
        let accept = UNNotificationAction(identifier: "ACCEPT", title: "Accept", options: [.foreground])
        let category = UNNotificationCategory(
            identifier: requestCategory,
            actions: [accept],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
        center.delegate = delegate
    }

    /// Asks once. iOS ignores repeat requests, so calling it on every refresh is
    /// harmless and means the prompt still appears for someone who upgraded.
    static func requestAuthorization() {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    static func post(
        title: String,
        body: String,
        childId: String? = nil,
        eventId: String? = nil,
        isRequest: Bool = false
    ) {
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
            else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            var info: [String: Any] = [:]
            if let childId { info["childId"] = childId }
            if let eventId { info["eventId"] = eventId }
            content.userInfo = info
            if isRequest {
                content.categoryIdentifier = requestCategory
            }
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}

/// Shows notifications while the app is open, and routes taps and the Accept
/// action to the child's settings page.
private final class ParentNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let childId = info["childId"] as? String else { return }
        let eventId = info["eventId"] as? String
        await MainActor.run {
            if response.actionIdentifier == "ACCEPT" {
                ParentRoute.pendingAcceptEventId = eventId
            }
            ParentRoute.pendingChildId = childId
            NotificationCenter.default.post(name: .parentOpenChild, object: nil)
        }
    }
}
