import FamilyControls
import Foundation
import ManagedSettings
import UIKit

/// An app iOS will confirm, either because its URL scheme answers or because
/// the system's installed-app list named it.
struct DetectedApp: Identifiable, Hashable {
    /// The URL scheme is both the probe and the identity of a catalogue entry.
    /// Apps found through the installed-app list may not register one.
    let scheme: String?
    let name: String
    let bundleID: String
    let symbol: String
    /// Handed over by the installed-app list; nil for scheme-only detections.
    let token: ApplicationToken?

    init(
        scheme: String? = nil,
        name: String,
        bundleID: String,
        symbol: String,
        token: ApplicationToken? = nil
    ) {
        self.scheme = scheme
        self.name = name
        self.bundleID = bundleID
        self.symbol = symbol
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
///
/// Only browsers are listed. VPN apps are deliberately not detected: iOS allows
/// one VPN at a time, so another VPN stops the filter tunnel rather than slipping
/// past it, and the parent can pause filtering on purpose to use a tailnet.
enum AppDetector {
    /// Every browser Netlock knows how to find, Safari excluded.
    static let browsers: [DetectedApp] = [
        DetectedApp(scheme: "googlechrome", name: "Chrome", bundleID: "com.google.chrome.ios", symbol: "globe"),
        DetectedApp(scheme: "firefox", name: "Firefox", bundleID: "org.mozilla.ios.Firefox", symbol: "flame"),
        DetectedApp(scheme: "firefox-focus", name: "Firefox Focus", bundleID: "org.mozilla.ios.Focus", symbol: "flame"),
        DetectedApp(scheme: "microsoft-edge", name: "Edge", bundleID: "com.microsoft.msedge", symbol: "globe"),
        DetectedApp(scheme: "brave", name: "Brave", bundleID: "com.brave.ios.browser", symbol: "shield.lefthalf.filled"),
        DetectedApp(scheme: "ddgQuickLink", name: "DuckDuckGo", bundleID: "com.duckduckgo.mobile.ios", symbol: "eyeglasses"),
        DetectedApp(scheme: "opera-http", name: "Opera", bundleID: "com.opera.OperaTouch", symbol: "globe"),
        DetectedApp(scheme: "ecosia", name: "Ecosia", bundleID: "com.ecosia.ecosiaapp", symbol: "leaf"),
        DetectedApp(scheme: "vivaldi", name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", symbol: "globe"),
        DetectedApp(scheme: "arc", name: "Arc", bundleID: "company.thebrowser.ArcMobile", symbol: "globe"),
        DetectedApp(scheme: "aloha", name: "Aloha", bundleID: "com.aloha.browser", symbol: "globe"),
        DetectedApp(scheme: "puffin", name: "Puffin", bundleID: "com.cloudmosa.puffinFree", symbol: "globe"),
        DetectedApp(scheme: "onionbrowser", name: "Onion Browser", bundleID: "com.onionbrowser.OnionBrowser", symbol: "circle.hexagongrid"),
        DetectedApp(scheme: "ghostery", name: "Ghostery", bundleID: "com.ghostery.ghosterybrowser", symbol: "ghost"),
    ]

    /// The browsers actually on this iPhone, in catalogue order followed by
    /// anything only the installed-app list knows about.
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
        browsers.filter { app in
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
        guard let bundleID = application.bundleIdentifier,
              let known = browsers.first(where: { $0.bundleID == bundleID })
        else { return nil }
        return DetectedApp(
            scheme: known.scheme,
            name: known.name,
            bundleID: known.bundleID,
            symbol: known.symbol,
            token: application.token
        )
    }
}
