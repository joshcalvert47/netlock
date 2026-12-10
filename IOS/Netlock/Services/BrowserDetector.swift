import FamilyControls
import Foundation
import ManagedSettings
import UIKit

/// An app iOS will confirm, either because its URL scheme answers or because
/// the system's installed-app list named it.
struct DetectedApp: Identifiable, Hashable {
    enum Kind: String, Hashable {
        case browser
        case vpn
    }

    /// The URL scheme is both the probe and the identity of a catalogue entry.
    /// Apps found through the installed-app list may not register one.
    let scheme: String?
    let name: String
    let bundleID: String
    let symbol: String
    let kind: Kind
    /// Handed over by the installed-app list; nil for scheme-only detections.
    let token: ApplicationToken?

    init(
        scheme: String? = nil,
        name: String,
        bundleID: String,
        symbol: String,
        kind: Kind,
        token: ApplicationToken? = nil
    ) {
        self.scheme = scheme
        self.name = name
        self.bundleID = bundleID
        self.symbol = symbol
        self.kind = kind
        self.token = token
    }

    var id: String { bundleID }
    var url: URL? { scheme.flatMap { URL(string: "\($0)://") } }
}

/// iOS has no "list installed apps" API, with one exception added in iOS 26.4:
/// `FamilyActivityData.installedApplications` returns the apps on the device
/// when the app holds the app-and-website-usage entitlement. Netlock uses it
/// when it is available, and falls back to URL-scheme probes otherwise — which
/// is the only unentitled way, and the reason the catalogue exists.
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

    /// Every VPN app Netlock knows how to find by URL scheme. The installed-app
    /// list finds more than this on iOS 26.4+, but these keep it working on the
    /// older releases the app still supports.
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

    /// The apps actually on this iPhone, in catalogue order followed by anything
    /// only the installed-app list knows about.
    @MainActor
    static func installed() async -> [DetectedApp] {
        var found = probedInstalled()
        for application in await installedApplications() {
            guard let entry = entry(for: application),
                  !found.contains(where: { $0.bundleID == entry.bundleID })
            else { continue }
            found.append(entry)
        }
        return found
    }

    /// The scheme probe on its own, for the synchronous first render.
    @MainActor
    static func probedInstalled() -> [DetectedApp] {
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
        app.token ?? Application(bundleIdentifier: app.bundleID).token
    }

    // MARK: - Installed-app list

    /// iOS 26.4 and later, with the data-access entitlement and authorization.
    /// Anything less returns an empty list and leaves the probes in charge.
    @MainActor
    private static func installedApplications() async -> [Application] {
        guard #available(iOS 26.4, *) else { return [] }
        guard AuthorizationCenter.shared.authorizationStatus == .approvedWithDataAccess else { return [] }
        return (try? await FamilyActivityData.shared.installedApplications) ?? []
    }

    private static func entry(for application: Application) -> DetectedApp? {
        guard let bundleID = application.bundleIdentifier else { return nil }
        if let known = catalogue.first(where: { $0.bundleID == bundleID }) {
            return DetectedApp(
                scheme: known.scheme,
                name: known.name,
                bundleID: known.bundleID,
                symbol: known.symbol,
                kind: known.kind,
                token: application.token
            )
        }

        let name = application.localizedDisplayName ?? bundleID
        guard isVPN(name: name) else { return nil }
        return DetectedApp(
            name: name,
            bundleID: bundleID,
            symbol: "shield.slash",
            kind: .vpn,
            token: application.token
        )
    }

    /// Words that only show up in the name of an app that holds a tunnel. A bare
    /// "vpn" catches the store's long tail (SuperVPN, Turbo VPN, VPN Proxy
    /// Master and the rest); the named ones do not put it in the title.
    private static let vpnKeywords = [
        "vpn", "wireguard", "tailscale", "psiphon", "mullvad", "lantern",
        "outline", "shadowsocks", "v2ray", "xray", "zerotier", "openvpn",
    ]

    private static func isVPN(name: String) -> Bool {
        let lowered = name.lowercased()
        return vpnKeywords.contains { lowered.contains($0) }
    }
}
