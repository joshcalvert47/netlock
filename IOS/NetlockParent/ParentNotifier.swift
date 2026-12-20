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
    private static let delegate = ParentNotificationDelegate()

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
        center.delegate = delegate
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

/// Shows notifications while the app is open, and routes taps and the Open
/// action to the child's settings page.
private final class ParentNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        if let childId = info["childId"] as? String, let eventId = info["eventId"] as? String {
            await MainActor.run {
                ParentNotifier.onForegroundPush?(childId, eventId)
                NotificationCenter.default.post(name: .parentPushReceived, object: nil)
            }
        }
        return [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let childId = info["childId"] as? String else { return }
        let eventId = info["eventId"] as? String
        await MainActor.run {
            ParentRoute.pendingChildId = childId
            // The app checks the loaded data: an open site request opens the
            // allow or deny screen, anything else opens the child page.
            if let eventId, !eventId.isEmpty {
                ParentRoute.pendingRequestId = eventId
            }
            NotificationCenter.default.post(name: .parentOpenChild, object: nil)
        }
    }
}
