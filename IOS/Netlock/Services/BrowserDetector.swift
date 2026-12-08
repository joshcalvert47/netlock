import FamilyControls
import Foundation
import ManagedSettings
import UIKit

/// An app iOS will confirm, because an installed app answers its URL scheme.
struct DetectedApp: Identifiable, Hashable {
    enum Kind: String, Hashable {
        case browser
        case vpn
    }

    /// The URL scheme is both the probe and the identity of the catalogue entry.
    let scheme: String
    let name: String
    let bundleID: String
    let symbol: String
    let kind: Kind

    var id: String { bundleID }
    var url: URL? { URL(string: "\(scheme)://") }
}

/// iOS has no "list installed apps" API. The supported way to find an app is to
/// declare its URL scheme in Info.plist and ask the system who answers, then turn
/// the bundle identifier into a shield token.
///
/// Both browsers and VPN apps are listed here: a browser can reach the web around
/// Safari's blocker, and a VPN can take DNS away from the filter.
enum AppDetector {
    /// Every browser Netlock knows how to find, Safari excluded.
    static let browsers: [DetectedApp] = [
        DetectedApp(scheme: "googlechrome", name: "Chrome", bundleID: "com.google.chrome.ios", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "firefox", name: "Firefox", bundleID: "org.mozilla.ios.Firefox", symbol: "flame", kind: .browser),
        DetectedApp(scheme: "firefox-focus", name: "Firefox Focus", bundleID: "org.mozilla.ios.Focus", symbol: "flame", kind: .browser),
        DetectedApp(scheme: "microsoft-edge", name: "Edge", bundleID: "com.microsoft.msedge", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "brave", name: "Brave", bundleID: "com.brave.ios.browser", symbol: "shield.lefthalf.filled", kind: .browser),
        DetectedApp(scheme: "ddgQuickLink", name: "DuckDuckGo", bundleID: "com.duckduckgo.mobile.ios", symbol: "eyeglasses", kind: .browser),
        DetectedApp(scheme: "opera-http", name: "Opera", bundleID: "com.opera.OperaTouch", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "ecosia", name: "Ecosia", bundleID: "com.ecosia.ecosiaapp", symbol: "leaf", kind: .browser),
        DetectedApp(scheme: "vivaldi", name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "arc", name: "Arc", bundleID: "company.thebrowser.ArcMobile", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "aloha", name: "Aloha", bundleID: "com.aloha.browser", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "puffin", name: "Puffin", bundleID: "com.cloudmosa.puffinFree", symbol: "globe", kind: .browser),
        DetectedApp(scheme: "onionbrowser", name: "Onion Browser", bundleID: "com.onionbrowser.OnionBrowser", symbol: "circle.hexagongrid", kind: .browser),
        DetectedApp(scheme: "ghostery", name: "Ghostery", bundleID: "com.ghostery.ghosterybrowser", symbol: "ghost", kind: .browser),
    ]

    /// Every VPN app Netlock knows how to find.
    static let vpns: [DetectedApp] = [
        DetectedApp(scheme: "nordvpn", name: "NordVPN", bundleID: "com.nordvpn.NordVPN", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "expressvpn", name: "ExpressVPN", bundleID: "com.expressvpn.ExpressVPN", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "surfshark", name: "Surfshark", bundleID: "com.surfshark.vpnclient.ios", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "protonvpn", name: "Proton VPN", bundleID: "ch.protonvpn.ios", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "mullvad", name: "Mullvad VPN", bundleID: "net.mullvad.vpn", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "windscribe", name: "Windscribe", bundleID: "com.windscribe.vpn", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "ipvanish", name: "IPVanish", bundleID: "com.ipvanish.IPVanish", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "pia", name: "Private Internet Access", bundleID: "com.privateinternetaccess.vpn", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "tunnelbear", name: "TunnelBear", bundleID: "com.tunnelbear.ios", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "cyberghost", name: "CyberGhost", bundleID: "com.cyberghostvpn.cyberghost", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "hotspotshield", name: "Hotspot Shield", bundleID: "com.anchorfree.hotspotshield", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "hideme", name: "hide.me", bundleID: "me.hide.vpn", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "vyprvpn", name: "VyprVPN", bundleID: "com.goldenfrog.vyprvpn", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "openvpn", name: "OpenVPN Connect", bundleID: "net.openvpn.connect.app", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "wireguard", name: "WireGuard", bundleID: "com.wireguard.ios", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "tailscale", name: "Tailscale", bundleID: "io.tailscale.ipn.ios", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "speedify", name: "Speedify", bundleID: "com.speedify.speedify", symbol: "shield.slash", kind: .vpn),
        DetectedApp(scheme: "psiphon", name: "Psiphon", bundleID: "com.psiphon3", symbol: "shield.slash", kind: .vpn),
    ]

    static var catalogue: [DetectedApp] { browsers + vpns }

    /// The apps actually installed on this iPhone, in catalogue order.
    @MainActor
    static func installed() -> [DetectedApp] {
        catalogue.filter { app in
            guard let url = app.url else { return false }
            return UIApplication.shared.canOpenURL(url)
        }
    }

    /// The Screen Time token for an app, if the system will hand one over.
    ///
    /// This can be nil when the catalogue bundle identifier is stale, so callers
    /// have to say so rather than quietly doing nothing.
    static func token(for app: DetectedApp) -> ApplicationToken? {
        Application(bundleIdentifier: app.bundleID).token
    }
}
