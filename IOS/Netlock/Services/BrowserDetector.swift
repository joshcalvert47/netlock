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

/// An app on the child phone, as shared with the parent phone. The parent sends
/// the bundle ids back; the child phone turns them into Screen Time tokens.
struct InstalledAppInfo: Codable, Equatable, Hashable, Identifiable {
    let id: String
    let name: String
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
    ]

    /// Popular apps children use, for the parent's app list. iOS lets an app
    /// check only the schemes in LSApplicationQueriesSchemes: 50 entries in
    /// older builds, but only 25 in builds linked with the iOS 27 SDK. The
    /// plist keeps the most common 25 first. Safari is added separately.
    static let commonApps: [DetectedApp] = [
        DetectedApp(scheme: "instagram", name: "Instagram", bundleID: "com.burbn.instagram", symbol: "camera"),
        DetectedApp(scheme: "snssdk1233", name: "TikTok", bundleID: "com.zhiliaoapp.musically", symbol: "music.note"),
        DetectedApp(scheme: "snapchat", name: "Snapchat", bundleID: "com.toyopagroup.picaboo", symbol: "camera.fill"),
        DetectedApp(scheme: "fb", name: "Facebook", bundleID: "com.facebook.Facebook", symbol: "person.2.fill"),
        DetectedApp(scheme: "fb-messenger", name: "Messenger", bundleID: "com.facebook.Messenger", symbol: "message.fill"),
        DetectedApp(scheme: "whatsapp", name: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", symbol: "message.fill"),
        DetectedApp(scheme: "telegram", name: "Telegram", bundleID: "ph.telegra.Telegraph", symbol: "paperplane.fill"),
        DetectedApp(scheme: "discord", name: "Discord", bundleID: "com.hammerandchisel.discord", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "reddit", name: "Reddit", bundleID: "com.reddit.Reddit", symbol: "bubble.left.and.bubble.right.fill"),
        DetectedApp(scheme: "twitter", name: "X", bundleID: "com.atebits.Tweetie2", symbol: "at"),
        DetectedApp(scheme: "pinterest", name: "Pinterest", bundleID: "pinterest", symbol: "pin.fill"),
        DetectedApp(scheme: "barcelona", name: "Threads", bundleID: "com.burbn.barcelona", symbol: "at"),
        DetectedApp(scheme: "bluesky", name: "Bluesky", bundleID: "xyz.blueskyweb.app", symbol: "cloud.fill"),
        DetectedApp(scheme: "sgnl", name: "Signal", bundleID: "org.whispersystems.signal", symbol: "lock.fill"),
        DetectedApp(scheme: "bereal", name: "BeReal", bundleID: "AlexisBarreyat.BeReal", symbol: "camera.fill"),
        DetectedApp(scheme: "capcut", name: "CapCut", bundleID: "com.lemon.lvoverseas", symbol: "scissors"),
        DetectedApp(scheme: "youtube", name: "YouTube", bundleID: "com.google.ios.youtube", symbol: "play.rectangle.fill"),
        DetectedApp(scheme: "nflx", name: "Netflix", bundleID: "com.netflix.Netflix", symbol: "play.tv.fill"),
        DetectedApp(scheme: "twitch", name: "Twitch", bundleID: "tv.twitch", symbol: "play.tv.fill"),
        DetectedApp(scheme: "disneyplus", name: "Disney+", bundleID: "com.disney.disneyplus", symbol: "play.rectangle.fill"),
        DetectedApp(scheme: "aiv", name: "Prime Video", bundleID: "com.amazon.aiv.AIVApp", symbol: "play.rectangle.fill"),
        DetectedApp(scheme: "spotify", name: "Spotify", bundleID: "com.spotify.client", symbol: "music.note"),
        DetectedApp(scheme: "soundcloud", name: "SoundCloud", bundleID: "com.soundcloud.TouchApp", symbol: "cloud.fill"),
        DetectedApp(scheme: "robloxmobile", name: "Roblox", bundleID: "com.roblox.robloxmobile", symbol: "cube.fill"),
        DetectedApp(scheme: "minecraft", name: "Minecraft", bundleID: "com.mojang.minecraftpe", symbol: "cube.fill"),
        DetectedApp(scheme: "fortnite", name: "Fortnite", bundleID: "com.epicgames.FortniteGame", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "clashofclans", name: "Clash of Clans", bundleID: "com.supercell.magic", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "clashroyale", name: "Clash Royale", bundleID: "com.supercell.scroll", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "brawlstars", name: "Brawl Stars", bundleID: "com.supercell.laser", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "amongus", name: "Among Us", bundleID: "com.innersloth.amongus", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "subwaysurfers", name: "Subway Surfers", bundleID: "com.kiloo.subwaysurfers", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "candycrush", name: "Candy Crush", bundleID: "com.midasplayer.apps.candycrushsaga", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "pokemongo", name: "Pokémon GO", bundleID: "com.nianticlabs.pokemongo", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "codmobile", name: "Call of Duty", bundleID: "com.activision.callofduty.shooter", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "tencentpubg", name: "PUBG Mobile", bundleID: "com.tencent.ig", symbol: "gamecontroller.fill"),
        DetectedApp(scheme: "comgooglemaps", name: "Google Maps", bundleID: "com.google.Maps", symbol: "map.fill"),
        DetectedApp(scheme: "bbciplayer", name: "BBC iPlayer", bundleID: "uk.co.bbc.iplayer", symbol: "play.tv.fill"),
        DetectedApp(scheme: "itvplayer", name: "ITVX", bundleID: "com.itv.itvplayer", symbol: "play.tv.fill"),
        DetectedApp(scheme: "all4", name: "Channel 4", bundleID: "uk.co.channel4.ios.4od", symbol: "play.tv.fill"),
        DetectedApp(scheme: "my5", name: "My5", bundleID: "com.channel5.demand5", symbol: "play.tv.fill"),
        DetectedApp(scheme: "googlegmail", name: "Gmail", bundleID: "com.google.Gmail", symbol: "envelope.fill"),
        DetectedApp(scheme: "com.amazon.mobile.shopping", name: "Amazon", bundleID: "com.amazon.AmazonUK", symbol: "bag.fill"),
        DetectedApp(scheme: "duolingo", name: "Duolingo", bundleID: "com.duolingo.DuolingoMobile", symbol: "graduationcap.fill"),
    ]

    /// The popular apps actually on this iPhone, found by scheme probe.
    @MainActor
    static func probedCommonApps() -> [DetectedApp] {
        commonApps.filter { app in
            guard let url = app.url else { return false }
            return UIApplication.shared.canOpenURL(url)
        }
    }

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

    /// Tokens the system handed over earlier, keyed by bundle identifier.
    /// A parent blocks an app by bundle identifier only. On newer iOS a fresh
    /// `Application(bundleIdentifier:)` can come back without a token, so keep
    /// the token from the installed-app list and use that first.
    @MainActor private static var tokenCache: [String: ApplicationToken] = [:]

    /// Fills the token cache from the installed-app list and the browser probes.
    @MainActor
    static func refreshTokenCache() async {
        var map = tokenCache
        for application in await installedApplications() {
            guard let bundleID = application.bundleIdentifier,
                  let token = application.token
            else { continue }
            map[bundleID] = token
        }
        for app in probedInstalled() + probedCommonApps() {
            if let token = app.token ?? Application(bundleIdentifier: app.bundleID).token {
                map[app.bundleID] = token
            }
        }
        tokenCache = map
    }

    /// The Screen Time token for a bundle identifier a parent sent.
    @MainActor
    static func token(forBundleID bundleID: String) -> ApplicationToken? {
        tokenCache[bundleID] ?? Application(bundleIdentifier: bundleID).token
    }

    // MARK: - Installed-app list

    /// Needs the data-access entitlement and authorization. Without them it
    /// returns an empty list and leaves the probes in charge.
    @MainActor
    private static func installedApplications() async -> [Application] {
        guard AuthorizationCenter.shared.authorizationStatus == .approvedWithDataAccess else { return [] }
        return (try? await FamilyActivityData.shared.installedApplications) ?? []
    }

    /// Every app on this iPhone, sorted by name, for the parent app's block
    /// list. Without the installed-app list (older iOS, no data access or not
    /// in the EU) Safari, the browsers and the common apps Netlock can probe
    /// are returned.
    @MainActor
    static func installedForParent() async -> [InstalledAppInfo] {
        var apps: [InstalledAppInfo] = []
        var seen: Set<String> = [NetlockShared.appBundleID]
        // Safari is always on iPhone and has no URL scheme to probe. Include it
        // even when iOS does not give the full installed-app list, so the
        // parent always has at least Safari to limit.
        let safariID = "com.apple.mobilesafari"
        if !seen.contains(safariID) {
            seen.insert(safariID)
            apps.append(InstalledAppInfo(id: safariID, name: "Safari"))
        }
        for application in await installedApplications() {
            guard let bundleID = application.bundleIdentifier,
                  !seen.contains(bundleID)
            else { continue }
            seen.insert(bundleID)
            if let token = application.token { tokenCache[bundleID] = token }
            let rawName = (application.localizedDisplayName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Do not send a guessed name. An empty name tells the parent phone
            // to look up the real App Store name.
            let fallback = AppMetadata.knownName(for: bundleID) ?? ""
            apps.append(InstalledAppInfo(id: bundleID, name: rawName.isEmpty ? fallback : rawName))
        }
        for app in probedInstalled() + probedCommonApps() where !seen.contains(app.bundleID) {
            seen.insert(app.bundleID)
            if let token = app.token ?? Application(bundleIdentifier: app.bundleID).token {
                tokenCache[app.bundleID] = token
            }
            apps.append(InstalledAppInfo(id: app.bundleID, name: app.name))
        }
        // Some iOS system apps come back with no display name. Try the public
        // App Store lookup for those so the parent gets a real name. The icons
        // stay on the parent phone's local cache, not in the server payload.
        let unresolved = apps.filter { app in
            AppMetadata.looksLikeBundleID(app.name, id: app.id) || app.name == app.id
        }.map(\.id)
        if !unresolved.isEmpty {
            await AppMetadataStore.shared.loadAll(ids: Array(unresolved.prefix(60)))
            apps = apps.map { app in
                guard AppMetadata.looksLikeBundleID(app.name, id: app.id) || app.name == app.id else {
                    return app
                }
                let found = AppMetadataStore.shared.knownDisplayName(for: app.id) ?? ""
                return InstalledAppInfo(id: app.id, name: found)
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
