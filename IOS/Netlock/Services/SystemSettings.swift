import SafariServices
import UIKit

/// Where a setting lives in the Settings app.
///
/// iOS still has no supported deep link into Settings, so each destination lists
/// its routes and stops at the first one that opens. The `settings-navigation:`
/// identifiers are the ones iOS 18 and later route its own panes with; the older
/// `prefs:root=` spellings stay behind them as fallbacks. If no route opens,
/// `onFailure` runs so the row can hand the parent the written path instead of
/// leaving the tap doing nothing. `openSettingsURLString` is never used: it lands
/// on Netlock's own page, which reads as the app jumping to the wrong screen.
struct SettingsPath {
    let symbol: String
    let title: String
    let path: String
    let destination: SystemSettings

    @MainActor
    func open(onFailure: @escaping () -> Void = {}) {
        destination.open(onFailure: onFailure)
    }

    static let screenTime = SettingsPath(
        symbol: "hourglass",
        title: "Set a Screen Time passcode",
        path: "Settings → Screen Time → Lock Screen Time Settings",
        destination: .screenTime
    )

    /// For the case where iOS will not ask again: the parent has to switch the
    /// access back on by hand.
    static let screenTimeAccess = SettingsPath(
        symbol: "hand.raised",
        title: "Turn Netlock back on",
        path: "Settings → Screen Time → Netlock",
        destination: .screenTime
    )

    static let vpn = SettingsPath(
        symbol: "lock.shield",
        title: "Check for a VPN",
        path: "Settings → General → VPN & Device Management → VPN",
        destination: .vpn
    )
}

/// The Settings panes Netlock points at, and the routes that still reach them.
enum SystemSettings {
    case screenTime
    case vpn

    /// The one pane Apple exposes directly, on iOS 26.2 and later.
    static var canOpenSafariExtensions: Bool {
        if #available(iOS 26.2, *) { return true }
        return false
    }

    @MainActor
    func open(onFailure: @escaping () -> Void = {}) {
        Task { await attempt(0, onFailure: onFailure) }
    }

    /// Opens Safari's extension settings. Pass one identifier to land on that
    /// extension's own page, or none to open the list with both Netlock rows.
    /// The system API can fail or be rate-limited, so it is retried, then
    /// older Safari pane links, and `onFailure` runs when nothing opened.
    @MainActor
    static func openSafariExtensions(
        for identifier: String? = nil,
        onFailure: @escaping () -> Void = {}
    ) {
        Task { @MainActor in
            if #available(iOS 26.2, *) {
                if await SFSafariSettingsBridge.openExtensionSettings(for: identifier) {
                    return
                }
            }
            let fallbacks = [
                "settings-navigation://com.apple.Settings.Safari",
                "prefs:root=SAFARI&path=WEB_EXTENSIONS",
                "prefs:root=SAFARI",
            ]
            for text in fallbacks {
                if let url = URL(string: text), await UIApplication.shared.open(url) {
                    return
                }
            }
            onFailure()
        }
    }

    /// Ordered from the newest working route to the oldest.
    private var candidates: [String] {
        switch self {
        case .screenTime:
            // The fragment lands on the passcode button inside Screen Time.
            return [
                "settings-navigation://com.apple.Settings.ScreenTime#Lock%20Screen%20Time%20Settings",
                "settings-navigation://com.apple.Settings.ScreenTime",
                "prefs:root=SCREEN_TIME#Lock%20Screen%20Time%20Settings",
                "prefs:root=SCREEN_TIME",
            ]
        case .vpn:
            return [
                "settings-navigation://com.apple.Settings.General/ManagedConfigurationList/VPN",
                "settings-navigation://com.apple.Settings.General/ManagedConfigurationList",
                "prefs:root=General&path=VPN",
                "prefs:root=General&path=ManagedConfigurationList",
            ]
        }
    }

    @MainActor
    private func attempt(_ index: Int, onFailure: @escaping () -> Void) async {
        let routes = candidates
        guard index < routes.count, let url = URL(string: routes[index]) else {
            onFailure()
            return
        }
        guard !(await UIApplication.shared.open(url)) else { return }
        guard index + 1 < routes.count else {
            onFailure()
            return
        }
        await attempt(index + 1, onFailure: onFailure)
    }
}

/// `SFSafariSettings` only exists on iOS 26.2 and later, so it is reached from a
/// small wrapper whose availability can be checked.
private enum SFSafariSettingsBridge {
    @available(iOS 26.2, *)
    static func openExtensionSettings(for identifier: String?) async -> Bool {
        let identifiers = identifier.map { [$0] } ?? [
            SafariBlockerController.identifier,
            SafariBlockerController.skinIdentifier,
        ]
        // A single identifier opens that extension's own detail page. iOS can
        // report a random error or rate limit here, so retry with short waits.
        let waits: [UInt64] = [0, 500, 1_200]
        for wait in waits {
            if wait > 0 {
                try? await Task.sleep(for: .milliseconds(wait))
            }
            if Task.isCancelled { return false }
            do {
                try await SFSafariSettings.openExtensionsSettings(forIdentifiers: identifiers)
                return true
            } catch {
                continue
            }
        }
        return false
    }
}
