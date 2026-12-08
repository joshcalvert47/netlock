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

    static let dns = SettingsPath(
        symbol: "gear",
        title: "Switch the profile on",
        path: "Settings → General → VPN & Device Management → DNS",
        destination: .dns
    )

    static let vpn = SettingsPath(
        symbol: "lock.shield",
        title: "Check for a VPN",
        path: "Settings → General → VPN & Device Management → VPN",
        destination: .vpn
    )

    static let appInstalls = SettingsPath(
        symbol: "arrow.down.app",
        title: "Stop new app installs",
        path: "Settings → Screen Time → Content & Privacy Restrictions → iTunes & App Store Purchases → Installing Apps → Don't Allow",
        destination: .appInstallRestrictions
    )

    static let safariExtension = SettingsPath(
        symbol: "safari",
        title: "Turn the extension on",
        path: "Settings → Apps → Safari → Extensions → Netlock",
        destination: .safariExtensions
    )
}

/// The Settings panes Netlock points at, and the routes that still reach them.
enum SystemSettings {
    case screenTime
    case appInstallRestrictions
    case dns
    case vpn
    case safariExtensions

    /// Must match the extension's bundle identifier, or Safari opens the wrong pane.
    static let safariExtensionIdentifier = "com.joshc.Netlock.SafariBlocker"

    static var canOpenSafariExtensions: Bool {
        if #available(iOS 26.2, *) { return true }
        return false
    }

    @MainActor
    func open(onFailure: @escaping () -> Void = {}) {
        if case .safariExtensions = self {
            Self.openSafariExtensions(onFailure: onFailure)
            return
        }
        Task { await attempt(0, onFailure: onFailure) }
    }

    /// The one pane Apple exposes directly, on iOS 26.2 and later.
    @MainActor
    static func openSafariExtensions(onFailure: @escaping () -> Void = {}) {
        if #available(iOS 26.2, *) {
            SFSafariSettings.openExtensionsSettings(
                forIdentifiers: [safariExtensionIdentifier]
            ) { error in
                guard error != nil else { return }
                Task { @MainActor in
                    await safariExtensions.attempt(0, onFailure: onFailure)
                }
            }
        } else {
            Task { await safariExtensions.attempt(0, onFailure: onFailure) }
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
        case .appInstallRestrictions:
            // Installing Apps sits inside iTunes & App Store Purchases, which in
            // turn needs Content & Privacy Restrictions to be on.
            return [
                "settings-navigation://com.apple.Settings.ScreenTime/CONTENT_PRIVACY/PURCHASES/Installing%20Apps",
                "settings-navigation://com.apple.Settings.ScreenTime/CONTENT_PRIVACY/PURCHASES",
                "settings-navigation://com.apple.Settings.ScreenTime/CONTENT_PRIVACY",
                "prefs:root=SCREEN_TIME&path=CONTENT_PRIVACY/PURCHASES",
                "prefs:root=SCREEN_TIME&path=CONTENT_PRIVACY",
            ]
        case .dns:
            // The DNS switch for a profile lives inside VPN & Device Management.
            return [
                "settings-navigation://com.apple.Settings.General/ManagedConfigurationList/DNS",
                "settings-navigation://com.apple.Settings.General/ManagedConfigurationList",
                "prefs:root=General&path=VPN/DNS",
                "prefs:root=General&path=ManagedConfigurationList",
            ]
        case .vpn:
            return [
                "settings-navigation://com.apple.Settings.General/ManagedConfigurationList/VPN",
                "settings-navigation://com.apple.Settings.General/ManagedConfigurationList",
                "prefs:root=General&path=VPN",
                "prefs:root=General&path=ManagedConfigurationList",
            ]
        case .safariExtensions:
            return [
                "settings-navigation://com.apple.Settings.Apps/com.apple.mobilesafari/WEB_EXTENSIONS",
                "prefs:root=SAFARI&path=WEB_EXTENSIONS",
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
