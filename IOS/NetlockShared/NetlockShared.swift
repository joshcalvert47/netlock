import Foundation

/// The one place the app and its two extensions can all read and write.
///
/// Without this, a takeover that happens while Netlock is suspended is invisible
/// until the app next launches, and the DeviceActivity extension cannot tell
/// what the app decided. Everything here is device-local: an App Group container,
/// nothing sent anywhere.
enum NetlockShared {
    /// Must match the App Group enabled on the app, VPN, Screen Time monitor and
    /// Safari blocker App IDs.
    static let appGroupID = "group.com.joshc.Netlock"

    static let defaults: UserDefaults = UserDefaults(suiteName: appGroupID) ?? .standard

    enum Key {
        static let events = "netlock.events"
        static let lockdownArmedAt = "netlock.lockdownArmedAt"
        static let lockdownReason = "netlock.lockdownReason"
        static let essentialsOn = "netlock.essentialsOn"
        static let paused = "netlock.paused"
        static let keywords = "netlock.keywords"
    }

    // MARK: - Pause

    /// The parent handed the VPN slot to another app on purpose. The extension
    /// reads this in `stopTunnel` so a deliberate stop does not arm the
    /// dead-man switch.
    static var isPaused: Bool {
        defaults.bool(forKey: Key.paused)
    }

    static func setPaused(_ paused: Bool) {
        defaults.set(paused, forKey: Key.paused)
    }

    // MARK: - Essentials

    /// Kept usable while the dead-man switch is on, so an outage never leaves a
    /// child unable to call home. Browsers are deliberately absent.
    static let essentialBundleIDs = [
        "com.apple.mobilephone",   // Phone
        "com.apple.facetime",      // FaceTime
        "com.apple.MobileSMS",     // Messages
    ]

    /// On unless a parent turned it off on the Screen Time tab.
    static var essentialsOn: Bool {
        defaults.object(forKey: Key.essentialsOn) as? Bool ?? true
    }

    static func setEssentialsOn(_ on: Bool) {
        defaults.set(on, forKey: Key.essentialsOn)
    }

    static var exemptBundleIDs: [String] {
        essentialsOn ? essentialBundleIDs : []
    }

    // MARK: - Event log

    /// Stored as property-list dictionaries rather than Codable so the same file
    /// compiles for the app (MainActor by default) and the extensions (not).
    private static func rawEvents() -> [[String: Any]] {
        defaults.array(forKey: Key.events) as? [[String: Any]] ?? []
    }

    struct Event {
        let date: Date
        let kind: String
        let detail: String
    }

    static func log(_ kind: String, _ detail: String) {
        var stored = rawEvents()
        stored.insert(["date": Date(), "kind": kind, "detail": detail], at: 0)
        if stored.count > 50 {
            stored.removeLast(stored.count - 50)
        }
        defaults.set(stored, forKey: Key.events)
    }

    static func events(limit: Int = 20) -> [Event] {
        rawEvents().prefix(limit).compactMap { entry in
            guard let date = entry["date"] as? Date,
                  let detail = entry["detail"] as? String else { return nil }
            return Event(date: date, kind: entry["kind"] as? String ?? "", detail: detail)
        }
    }

    static func clearEvents() {
        defaults.removeObject(forKey: Key.events)
    }

    // MARK: - Lockdown marker

    /// Written by whichever side arms the lock — the app, or the VPN extension
    /// when iOS stops the tunnel with Netlock suspended — so the app can say
    /// when protection went down and why.
    static func markLockdownArmed(reason: String) {
        defaults.set(Date(), forKey: Key.lockdownArmedAt)
        defaults.set(reason, forKey: Key.lockdownReason)
        log("lockdown", reason)
    }

    static func clearLockdownMark() {
        defaults.removeObject(forKey: Key.lockdownArmedAt)
        defaults.removeObject(forKey: Key.lockdownReason)
    }

    static var lockdownArmedAt: Date? {
        defaults.object(forKey: Key.lockdownArmedAt) as? Date
    }

    static var lockdownReason: String? {
        defaults.string(forKey: Key.lockdownReason)
    }

    // MARK: - Keyword filter

    /// Built-in words. They are always on: the app offers no switch and no way
    /// to remove them. The only choice is to add more words. The list is the
    /// same as the Android app's `Keywords.defaults`.
    static let defaultKeywords: [String] = [
        "bdsm", "blowjob", "bongacams", "brazzers", "camgirl", "camwhores",
        "chaturbate", "childporn", "daftsex", "e621", "eporner", "erotic",
        "fansly", "fapello", "fetish", "handjob", "hentai", "hqporner",
        "jailbait", "livejasmin", "lolicon", "milf", "motherless", "nhentai",
        "nude", "nudes", "nudity", "onlyfans", "playboy", "porn", "porno",
        "pornhub", "redtube", "rule34", "sexcam", "sexchat", "sexting",
        "sextube", "sexy", "shotacon", "spankbang", "stripchat", "threesome",
        "upskirt", "voyeur", "xhamster", "xnxx", "xvideo", "xvideos", "xxx",
        "youporn",
    ]

    static let maxKeywords = 50

    /// One lowercase word of 3 to 30 letters, digits or hyphens, or nil.
    static func normaliseKeyword(_ raw: String) -> String? {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard word.count >= 3, word.count <= 30 else { return nil }
        guard word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            return nil
        }
        guard word.first != "-", word.last != "-" else { return nil }
        return word
    }

    /// Words the parent added. Kept in the App Group so the VPN and Safari
    /// extensions read the same list without being told.
    static var userKeywords: [String] {
        get {
            let stored = defaults.stringArray(forKey: Key.keywords) ?? []
            var list: [String] = []
            for raw in stored {
                guard let word = normaliseKeyword(raw),
                      !defaultKeywords.contains(word),
                      !list.contains(word)
                else { continue }
                list.append(word)
            }
            return Array(list.prefix(maxKeywords))
        }
        set {
            var list: [String] = []
            for raw in newValue {
                guard let word = normaliseKeyword(raw), !list.contains(word) else { continue }
                list.append(word)
            }
            defaults.set(Array(list.prefix(maxKeywords)), forKey: Key.keywords)
        }
    }

    /// Everything the filter uses: built-in words, then the parent's words.
    static var allKeywords: [String] {
        defaultKeywords + userKeywords.filter { !defaultKeywords.contains($0) }
    }

    /// Adds one word. False when the word is not allowed, is already in the
    /// list, or the list is full.
    static func addKeyword(_ raw: String) -> Bool {
        guard let word = normaliseKeyword(raw) else { return false }
        var list = userKeywords
        guard !defaultKeywords.contains(word),
              !list.contains(word),
              list.count < maxKeywords
        else { return false }
        list.append(word)
        userKeywords = list
        return true
    }

    static func removeKeyword(_ word: String) {
        userKeywords = userKeywords.filter { $0 != word }
    }

    /// True when a host name holds any keyword. This is the DNS side: such a
    /// lookup is refused by the tunnel before it leaves the phone.
    static func hostContainsKeyword(_ host: String, keywords: [String]? = nil) -> Bool {
        let name = host.lowercased()
        let words = keywords ?? allKeywords
        for word in words where !word.isEmpty {
            if name.contains(word) { return true }
        }
        return false
    }

    // MARK: - Safari keyword rules

    /// Search engines whose result pages are checked for blocked words. Each
    /// entry is a content-blocker domain pattern: `*google.com` covers
    /// google.com and its subdomains.
    static let searchEngineDomains: [String] = [
        "*google.com", "*google.co.uk", "*google.ca", "*google.com.au",
        "*google.co.nz", "*google.ie", "*google.co.za", "*google.co.in",
        "*google.de", "*google.fr", "*google.es", "*google.it",
        "*google.nl", "*google.be", "*google.ch", "*google.at",
        "*google.se", "*google.no", "*google.dk", "*google.fi",
        "*google.pl", "*google.pt", "*google.gr", "*google.cz",
        "*google.com.br", "*google.com.mx", "*google.com.ar", "*google.co.jp",
        "*google.com.sg", "*google.com.hk", "*google.com.tw", "*google.co.kr",
        "*google.com.tr", "*bing.com", "*duckduckgo.com", "*search.yahoo.com",
        "*yandex.com", "*yandex.ru", "*ecosia.org", "*search.brave.com",
        "*startpage.com", "*qwant.com", "*youtube.com", "*mojeek.com",
    ]

    /// Safari content-blocker rules built from the keyword list.
    ///
    /// Two rules per word. One blocks a search result page whose URL holds the
    /// word, on the engines above. The other blocks web images whose link
    /// holds the word, so the Web section is filtered and nothing outside the
    /// browser is touched. A word holds only letters, digits and hyphens, so
    /// it is a valid pattern for Safari's regex subset as it is.
    static func keywordRules(keywords: [String]? = nil) -> [[String: Any]] {
        let words = keywords ?? allKeywords
        var rules: [[String: Any]] = []
        for word in words {
            rules.append([
                "trigger": [
                    "url-filter": word,
                    "if-domain": searchEngineDomains,
                ],
                "action": ["type": "block"],
            ])
            rules.append([
                "trigger": [
                    "url-filter": word,
                    "resource-type": ["image"],
                ],
                "action": ["type": "block"],
            ])
        }
        return rules
    }
}
