import SafariServices
import UIKit

/// Where a setting lives in the Settings app.
///
/// iOS still has no public deep link into Settings, so each destination lists its
/// routes and stops at the first one that opens. The device-management panes (DNS,
/// VPN) keep their `prefs:root=General&path=…` spelling: the
/// `settings-navigation:` identifiers for those panes are guesses that land on the
/// wrong screen. If nothing opens, the button does nothing and the path stays on
/// screen to follow by hand. `openSettingsURLString` is never used: it lands on
/// Netlock's own page, which reads as the app jumping to the wrong screen.
struct SettingsPath {
    let symbol: String
    let title: String
    let path: String
    let destination: SystemSettings

    @MainActor
    func open() {
        destination.open()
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
    func open() {
        if case .safariExtensions = self {
            Self.openSafariExtensions()
            return
        }
        attempt(0)
    }

    /// The one pane Apple exposes directly, on iOS 26.2 and later.
    @MainActor
    static func openSafariExtensions() {
        if #available(iOS 26.2, *) {
            SFSafariSettings.openExtensionsSettings(
                forIdentifiers: [safariExtensionIdentifier]
            ) { error in
                guard error != nil else { return }
                Task { @MainActor in safariExtensions.attempt(0) }
            }
        } else {
            safariExtensions.attempt(0)
        }
    }

    /// Ordered from the newest working route to the oldest.
    private var candidates: [String] {
        switch self {
        case .dns:
            // The DNS switch for an installed configuration lives inside VPN &
            // Device Management. The `VPN/DNS` path is the current one; the
            // ManagedConfigurationList form is the older spelling of the same
            // pane, and the list itself is one tap short of the switch.
            return [
                "prefs:root=General&path=VPN/DNS",
                "prefs:root=General&path=ManagedConfigurationList/DNS",
                "prefs:root=General&path=ManagedConfigurationList",
                "settings-navigation://com.apple.Settings.General",
            ]
        case .vpn:
            return [
                "prefs:root=General&path=ManagedConfigurationList/VPN",
                "prefs:root=General&path=VPN",
                "prefs:root=General&path=ManagedConfigurationList",
                "settings-navigation://com.apple.Settings.General",
            ]
        case .screenTime:
            // `prefs:` first for the same reason as DNS: the Screen Time pane
            // resolves there, while the `settings-navigation:` spelling has not.
            // The fragment centres the passcode button once the pane is open.
            return [
                "prefs:root=SCREEN_TIME#Lock%20Screen%20Time%20Settings",
                "prefs:root=SCREEN_TIME",
                "settings-navigation://com.apple.Settings.ScreenTime",
                "App-prefs:root=SCREEN_TIME",
            ]
        case .appInstallRestrictions:
            return [
                "prefs:root=SCREEN_TIME&path=CONTENT_PRIVACY/PURCHASES",
                "prefs:root=SCREEN_TIME&path=CONTENT_PRIVACY",
                "settings-navigation://com.apple.Settings.ScreenTime/CONTENT_PRIVACY",
                "App-prefs:root=SCREEN_TIME&path=CONTENT_PRIVACY",
            ]
        case .safariExtensions:
            return [
                "settings-navigation://com.apple.Settings.Apps/com.apple.mobilesafari/WEB_EXTENSIONS",
                "prefs:root=SAFARI&path=WEB_EXTENSIONS",
                "App-prefs:root=SAFARI&path=WEB_EXTENSIONS",
            ]
        }
    }

    @MainActor
    private func attempt(_ index: Int) {
        guard index < candidates.count, let url = URL(string: candidates[index]) else { return }
        UIApplication.shared.open(url, options: [:]) { opened in
            guard !opened else { return }
            Task { @MainActor in self.attempt(index + 1) }
        }
    }
}
