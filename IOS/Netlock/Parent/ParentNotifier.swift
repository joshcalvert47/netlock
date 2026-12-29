import UIKit
import UserNotifications

/// A child request from a notification or a row that should open the child's
/// settings page. The view reads and clears it.
@MainActor
enum ParentRoute {
    static var pendingChildId: String?
    static var pendingAcceptEventId: String?
    /// A site request the parent tapped. The child page opens the allow or deny prompt for it.
    static var pendingRequestId: String?
}

/// Where a notification tap or its Open button should take the parent.
extension Notification.Name {
    static let parentOpenChild = Notification.Name("parentOpenChild")
    /// A remote push arrived while the app was in the foreground.
    static let parentPushReceived = Notification.Name("parentPushReceived")
}

/// Notifications for the parent phone. Local notifications cover the polling
/// fallback; remote push (APNs) arrives through the same delegate when the
/// Worker has push keys.
enum ParentNotifier {
    static let requestCategory = "NETLOCK_REQUEST"

    private static let center = UNUserNotificationCenter.current()

    /// Called when the app gets a remote push in the foreground, so the model
    /// can mark that event as seen and skip a duplicate local notification.
    static var onForegroundPush: ((String, String) -> Void)?

    /// Must be called before the app finishes launching so notifications show
    /// while the app is open and taps reach the delegate.
    static func setup() {
        let open = UNNotificationAction(identifier: "VIEW", title: "Open", options: [.foreground])
        let category = UNNotificationCategory(
            identifier: requestCategory,
            actions: [open],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    /// Asks once. iOS ignores repeat requests, so calling it on every refresh is
    /// harmless and means the prompt still appears for someone who upgraded.
    static func requestAuthorization() {
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    guard granted else { return }
                    Task { @MainActor in ParentPush.register() }
                }
            case .authorized, .provisional, .ephemeral:
                Task { @MainActor in ParentPush.register() }
            default:
                break
            }
        }
    }

    /// Event ids of parent notifications still shown on this phone. A refresh
    /// uses them to skip a second local notification for a push that already
    /// arrived while the app was in the background.
    static func deliveredPushes() async -> [(String, String)] {
        let delivered = await center.deliveredNotifications()
        var out: [(String, String)] = []
        for item in delivered {
            let info = item.request.content.userInfo
            guard let childId = info["childId"] as? String,
                  let eventId = info["eventId"] as? String,
                  !childId.isEmpty, !eventId.isEmpty
            else { continue }
            out.append((childId, eventId))
        }
        return out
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
            // The same event always uses the same id, so a repeat replaces
            // the old banner instead of adding a second one.
            let identifier = eventId.map { "local-\($0)" } ?? UUID().uuidString
            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}
