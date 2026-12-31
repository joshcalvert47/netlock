import Combine
import SwiftUI
import UIKit

/// One App Store lookup result, cached on this phone only.
struct AppStoreEntry: Codable, Equatable {
    let name: String
    let artworkURL: URL?
}

/// Names and SF Symbols for common iPhone apps, so a bundle identifier is never
/// shown as the app name when a known name exists. The parent phone also looks
/// up App Store apps for their real name and icon, and keeps the result in its
/// local cache. Nothing extra is sent to the family server.
enum AppMetadata {
    static let knownNames: [String: String] = [
        "com.apple.AppStore": "App Store",
        "com.apple.mobilesafari": "Safari",
        "com.apple.MobileSMS": "Messages",
        "com.apple.mobilemail": "Mail",
        "com.apple.mobilephone": "Phone",
        "com.apple.Maps": "Maps",
        "com.apple.camera": "Camera",
        "com.apple.mobileslideshow": "Photos",
        "com.apple.Music": "Music",
        "com.apple.tv": "TV",
        "com.apple.podcasts": "Podcasts",
        "com.apple.news": "News",
        "com.apple.stocks": "Stocks",
        "com.apple.weather": "Weather",
        "com.apple.reminders": "Reminders",
        "com.apple.mobilenotes": "Notes",
        "com.apple.mobilecal": "Calendar",
        "com.apple.MobileAddressBook": "Contacts",
        "com.apple.facetime": "FaceTime",
        "com.apple.iBooks": "Books",
        "com.apple.shortcuts": "Shortcuts",
        "com.apple.Health": "Health",
        "com.apple.Fitness": "Fitness",
        "com.apple.Watch": "Watch",
        "com.apple.Passbook": "Wallet",
        "com.apple.measure": "Measure",
        "com.apple.compass": "Compass",
        "com.apple.VoiceMemos": "Voice Memos",
        "com.apple.mobiletimer": "Clock",
        "com.apple.calculator": "Calculator",
        "com.apple.Home": "Home",
        "com.apple.DocumentsApp": "Files",
        "com.apple.FindMy": "Find My",
        "com.apple.tips": "Tips",
        "com.apple.Translate": "Translate",
        "com.apple.Preferences": "Settings",
        "com.apple.mobileipod": "Videos",
        "com.apple.MobileStore": "Apple Store",
        "com.apple.freeform": "Freeform",
        "com.apple.Journal": "Journal",
        "com.apple.Passwords": "Passwords",
        "com.apple.graphic-icon.phone": "Phone",
        "com.google.chrome.ios": "Chrome",
        "org.mozilla.ios.Firefox": "Firefox",
        "org.mozilla.ios.Focus": "Firefox Focus",
        "com.microsoft.msedge": "Edge",
        "com.brave.ios.browser": "Brave",
        "com.duckduckgo.mobile.ios": "DuckDuckGo",
        "com.opera.OperaTouch": "Opera",
        "com.ecosia.ecosiaapp": "Ecosia",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "company.thebrowser.ArcMobile": "Arc",
        "com.zhiliaoapp.musically": "TikTok",
        "com.burbn.instagram": "Instagram",
        "com.facebook.Facebook": "Facebook",
        "com.facebook.Messenger": "Messenger",
        "com.google.ios.youtube": "YouTube",
        "com.google.YouTube": "YouTube",
        "com.spotify.client": "Spotify",
        "com.netflix.Netflix": "Netflix",
        "com.toyopagroup.picaboo": "Snapchat",
        "com.snapchat.client.snapchat": "Snapchat",
        "net.whatsapp.WhatsApp": "WhatsApp",
        "com.whatsapp.WhatsApp": "WhatsApp",
        "ph.telegra.Telegraph": "Telegram",
        "org.telegram.TelegramHD": "Telegram",
        "com.hammerandchisel.discord": "Discord",
        "com.discord.Discord": "Discord",
        "com.reddit.Reddit": "Reddit",
        "pinterest": "Pinterest",
        "com.pinterest": "Pinterest",
        "com.twitter.android": "X",
        "com.atebits.Tweetie2": "X",
        "com.burbn.barcelona": "Threads",
        "xyz.blueskyweb.app": "Bluesky",
        "org.whispersystems.signal": "Signal",
        "AlexisBarreyat.BeReal": "BeReal",
        "com.lemon.lvoverseas": "CapCut",
        "tv.twitch": "Twitch",
        "com.disney.disneyplus": "Disney+",
        "com.amazon.aiv.AIVApp": "Prime Video",
        "com.soundcloud.TouchApp": "SoundCloud",
        "com.google.Maps": "Google Maps",
        "uk.co.bbc.iplayer": "BBC iPlayer",
        "com.itv.itvplayer": "ITVX",
        "uk.co.channel4.ios.4od": "Channel 4",
        "com.channel5.demand5": "My5",
        "com.google.Gmail": "Gmail",
        "com.amazon.AmazonUK": "Amazon",
        "com.duolingo.DuolingoMobile": "Duolingo",
        "com.amazon.Amazon": "Amazon",
        "com.ubercab.UberClient": "Uber",
        "com.roblox.robloxmobile": "Roblox",
        "com.mojang.minecraftpe": "Minecraft",
        "com.epicgames.FortniteGame": "Fortnite",
        "com.supercell.scroll": "Clash Royale",
        "com.supercell.magic": "Clash of Clans",
        "com.supercell.laser": "Brawl Stars",
        "com.innersloth.amongus": "Among Us",
        "com.kiloo.subwaysurfers": "Subway Surfers",
        "com.midasplayer.apps.candycrushsaga": "Candy Crush",
        "com.nianticlabs.pokemongo": "Pokémon GO",
        "com.activision.callofduty.shooter": "Call of Duty",
        "com.tencent.ig": "PUBG Mobile",
        "com.apple.Pages": "Pages",
        "com.apple.Numbers": "Numbers",
        "com.apple.Keynote": "Keynote",
        "com.apple.iMovie": "iMovie",
        "com.apple.GarageBand": "GarageBand",
        "com.apple.Clips": "Clips",
        "com.apple.Playgrounds": "Swift Playgrounds",
        "com.apple.supportapp": "Apple Support",
        "com.apple.itunesu": "iTunes U",
        "com.apple.Classroom": "Classroom",
        "com.apple.Schoolwork": "Schoolwork",
    ]

    static let knownSymbols: [String: String] = [
        "com.apple.AppStore": "bag.fill",
        "com.apple.mobilesafari": "safari.fill",
        "com.apple.MobileSMS": "message.fill",
        "com.apple.mobilemail": "envelope.fill",
        "com.apple.mobilephone": "phone.fill",
        "com.apple.Maps": "map.fill",
        "com.apple.camera": "camera.fill",
        "com.apple.mobileslideshow": "photo.fill",
        "com.apple.Music": "music.note",
        "com.apple.tv": "tv.fill",
        "com.apple.podcasts": "mic.fill",
        "com.apple.news": "newspaper.fill",
        "com.apple.stocks": "chart.line.uptrend.xyaxis",
        "com.apple.weather": "cloud.sun.fill",
        "com.apple.reminders": "list.bullet",
        "com.apple.mobilenotes": "note.text",
        "com.apple.mobilecal": "calendar",
        "com.apple.MobileAddressBook": "person.crop.circle.fill",
        "com.apple.facetime": "video.fill",
        "com.apple.iBooks": "book.fill",
        "com.apple.shortcuts": "square.stack.3d.up.fill",
        "com.apple.Health": "heart.fill",
        "com.apple.Fitness": "figure.run",
        "com.apple.Watch": "applewatch",
        "com.apple.Passbook": "wallet.pass.fill",
        "com.apple.measure": "ruler.fill",
        "com.apple.compass": "safari.fill",
        "com.apple.VoiceMemos": "waveform",
        "com.apple.mobiletimer": "clock.fill",
        "com.apple.calculator": "plus.forwardslash.minus",
        "com.apple.Home": "house.fill",
        "com.apple.DocumentsApp": "folder.fill",
        "com.apple.FindMy": "location.fill",
        "com.apple.Preferences": "gearshape.fill",
        "com.apple.MobileStore": "bag.fill",
        "com.google.chrome.ios": "globe",
        "org.mozilla.ios.Firefox": "flame.fill",
        "org.mozilla.ios.Focus": "flame.fill",
        "com.microsoft.msedge": "globe",
        "com.brave.ios.browser": "shield.lefthalf.filled",
        "com.duckduckgo.mobile.ios": "eyeglasses",
        "com.zhiliaoapp.musically": "music.note",
        "com.burbn.instagram": "camera",
        "com.facebook.Facebook": "person.2.fill",
        "com.google.ios.youtube": "play.rectangle.fill",
        "com.google.YouTube": "play.rectangle.fill",
        "com.spotify.client": "music.note",
        "com.netflix.Netflix": "play.tv.fill",
        "com.snapchat.client.snapchat": "camera.fill",
        "com.whatsapp.WhatsApp": "message.fill",
        "org.telegram.TelegramHD": "paperplane.fill",
        "com.discord.Discord": "gamecontroller.fill",
        "com.reddit.Reddit": "bubble.left.and.bubble.right.fill",
        "com.roblox.robloxmobile": "cube.fill",
        "com.mojang.minecraftpe": "cube.fill",
    ]

    static func knownName(for id: String) -> String? {
        knownNames[id]
    }

    static func knownSymbol(for id: String) -> String? {
        knownSymbols[id]
    }

    /// True when the reported name is just the bundle identifier (or another
    /// reverse-DNS identifier). Those should be replaced by a readable name.
    static func looksLikeBundleID(_ value: String, id: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if trimmed.caseInsensitiveCompare(id) == .orderedSame { return true }
        // Only a compact lower-case reverse-DNS string is an identifier. Real
        // app names can hold dots too, like "1.1.1.1" or "P.I.G.", and must
        // not be replaced by a guessed name.
        if trimmed.contains("."), !trimmed.contains(" "),
           trimmed == trimmed.lowercased(),
           trimmed.range(of: "^[a-z][a-z0-9_]*(\\.[a-z0-9_]+)+$", options: .regularExpression) != nil {
            return true
        }
        return false
    }

    /// A readable fallback for an app we have no name for yet.
    static func cleanedName(for id: String) -> String {
        let parts = id.split(separator: ".").map(String.init)
        guard let last = parts.last, !last.isEmpty else { return "App" }
        // Split simple camelCase, for example "MyApp" stays "MyApp".
        var words: [String] = []
        var current = ""
        for character in last {
            if character.isUppercase && !current.isEmpty && !(current.last?.isUppercase ?? false) {
                words.append(current)
                current = String(character)
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { words.append(current) }
        let joined = words.joined(separator: " ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }
}

/// Loads app names and icons from the public App Store lookup API and keeps
/// them on this phone. The family server never receives icons or lookups.
@MainActor
final class AppMetadataStore: ObservableObject {
    static let shared = AppMetadataStore()

    @Published private(set) var entries: [String: AppStoreEntry] = [:]
    private var missing: Set<String> = []
    private var loading: Set<String> = []

    private struct LookupResponse: Decodable {
        let results: [LookupResult]
    }

    private struct LookupResult: Decodable {
        let trackName: String?
        let artworkUrl512: String?
        let artworkUrl100: String?
        let bundleId: String?
    }

    private static var cacheFileURL: URL {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent("netlock-app-metadata.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.cacheFileURL),
           let saved = try? JSONDecoder().decode([String: AppStoreEntry].self, from: data) {
            entries = saved
        }
    }

    func displayName(id: String, reported: String) -> String {
        let trimmed = reported.trimmingCharacters(in: .whitespacesAndNewlines)
        if let known = AppMetadata.knownName(for: id) {
            return known
        }
        // A name read from the App Store is more accurate than a guessed name
        // the child phone may have sent for an unresolved app.
        if let fetched = entries[id]?.name, !fetched.isEmpty {
            return fetched
        }
        if !AppMetadata.looksLikeBundleID(trimmed, id: id) {
            return trimmed
        }
        return AppMetadata.cleanedName(for: id)
    }

    /// A real name for this app when one is known on this phone, else nil.
    func knownDisplayName(for id: String) -> String? {
        if let known = AppMetadata.knownName(for: id) { return known }
        if let fetched = entries[id]?.name, !fetched.isEmpty { return fetched }
        return nil
    }

    func symbol(for id: String) -> String {
        AppMetadata.knownSymbol(for: id) ?? "app.fill"
    }

    func artworkURL(for id: String) -> URL? {
        entries[id]?.artworkURL
    }

    func load(id: String) async {
        guard !id.isEmpty else { return }
        if entries[id] != nil || missing.contains(id) || loading.contains(id) { return }
        // No App Store page for our own app or private Apple daemons.
        if id == NetlockShared.appBundleID || id.hasPrefix("com.apple.internal") {
            missing.insert(id)
            return
        }
        loading.insert(id)
        defer { loading.remove(id) }

        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "bundleId", value: id),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "limit", value: "1"),
            URLQueryItem(name: "country", value: "US"),
        ]
        guard let url = components?.url else {
            missing.insert(id)
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                missing.insert(id)
                return
            }
            let decoded = try JSONDecoder().decode(LookupResponse.self, from: data)
            guard let first = decoded.results.first,
                  first.bundleId == nil || first.bundleId?.caseInsensitiveCompare(id) == .orderedSame,
                  let artwork = first.artworkUrl512 ?? first.artworkUrl100
            else {
                missing.insert(id)
                return
            }
            let name = [first.trackName, AppMetadata.knownName(for: id)]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
                ?? AppMetadata.cleanedName(for: id)
            entries[id] = AppStoreEntry(name: name, artworkURL: URL(string: artwork))
            saveDiskCache()
        } catch {
            // Keep it retryable next launch rather than remembering a network failure.
        }
    }

    func loadAll(ids: [String]) async {
        var seen: Set<String> = []
        let pending = ids.filter { id in
            !id.isEmpty && entries[id] == nil && !missing.contains(id) && seen.insert(id).inserted
        }
        guard !pending.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for id in pending {
                group.addTask { [weak self] in
                    await self?.load(id: id)
                }
            }
        }
    }

    private func saveDiskCache() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: Self.cacheFileURL, options: .atomic)
    }
}

/// Shows the app icon from the App Store when one is available, and a themed
/// symbol tile otherwise. Tapping parents never wait on the network for a row.
struct AppIconView: View {
    let id: String
    let tint: Color
    var size: CGFloat = 32
    @ObservedObject private var meta = AppMetadataStore.shared

    var body: some View {
        Group {
            if let url = meta.artworkURL(for: id) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: size, height: size)
                            .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .accessibilityHidden(true)
        .task(id: id) {
            await meta.load(id: id)
        }
    }

    private var fallback: some View {
        Image(systemName: meta.symbol(for: id))
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                tint.opacity(0.14),
                in: RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
            )
    }
}
