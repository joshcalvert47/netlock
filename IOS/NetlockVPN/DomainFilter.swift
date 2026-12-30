import Foundation

/// Suffix blocklist shipped inside the extension. A name is blocked when it or
/// any parent domain is listed, so "example.com" also covers "a.b.example.com".
struct DomainFilter {
    private let domains: Set<String>
    /// Gambling hosts. Applied only while the App Group flag is on, so a parent
    /// can switch this layer off without touching the adult and threat list.
    private let gambling: Set<String>
    /// Names that must never be blocked, whatever the list says. The tunnel's
    /// own resolver lives here: blocking the resolver's domain would break the
    /// encrypted lookups the tunnel depends on.
    private let allowed: Set<String>
    /// Built-in keywords plus the parent's words. A name that holds one is
    /// refused even when the domain itself is not on the list.
    private let keywords: [String]
    /// Sites a parent allowed, each with an optional end time. An allowed site
    /// wins over the blocklist and over the keyword list.
    private let allowedSites: [(domain: String, until: Date?)]

    init(
        domains: Set<String>,
        allowed: Set<String> = [],
        allowedSites: [(domain: String, until: Date?)] = [],
        keywords: [String] = [],
        gambling: Set<String> = []
    ) {
        self.domains = domains
        self.gambling = gambling
        self.allowed = allowed
        self.allowedSites = allowedSites
        self.keywords = keywords
    }

    /// `extra` carries the sites the parent added in the app. They are passed
    /// in each time the tunnel starts, so the extension never needs to read the
    /// app's storage — and never needs an App Group to do it.
    init(
        bundle: Bundle,
        extra: [String] = [],
        allowed: [String] = [],
        allowedSites: [(domain: String, until: Date?)] = [],
        keywords: [String] = []
    ) {
        var list = Self.load(bundle: bundle)
        // The generated list can be older than this build, so the bypass
        // hosts ship in code as well.
        list.formUnion(Self.bypassDomains)
        for raw in extra {
            if let name = Self.normalise(raw) {
                list.insert(name)
            }
        }
        self.domains = list
        self.gambling = Self.load(bundle: bundle, resource: "gambling")
        // The App Store hosts always pass, so the filter never blocks app
        // downloads. Only the app-install lock in Screen Time stops them.
        self.allowed = Set(allowed.compactMap(Self.normalise)).union(Self.installDomains)
        self.allowedSites = allowedSites.compactMap { entry in
            guard let name = Self.normalise(entry.domain) else { return nil }
            return (domain: name, until: entry.until)
        }
        self.keywords = keywords
    }

    /// Apple hosts the App Store needs to download and install apps.
    static let installDomains: Set<String> = [
        "apps.apple.com",
        "itunes.apple.com",
        "mzstatic.com",
        "appstore.apple.com",
        "storekit.apple.com",
        "aaplimg.com",
    ]

    var count: Int { domains.count }

    func blocks(_ host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        guard !name.isEmpty else { return false }

        // The allowed name still wins, so the tunnel's own resolver and the
        // App Store install hosts stay reachable even if a keyword or the
        // blocklist names them.
        if isAllowed(name) { return false }
        if NetlockShared.hostContainsKeyword(name, keywords: keywords) {
            return true
        }

        let gamblingOn = NetlockShared.gamblingFilterOn
        while true {
            if domains.contains(name) { return true }
            if gamblingOn && gambling.contains(name) { return true }
            guard let dot = name.firstIndex(of: ".") else { return false }
            name = String(name[name.index(after: dot)...])
            if name.isEmpty { return false }
        }
    }

    /// True when the name or any parent domain is on the allow list, either
    /// the fixed one (resolver, App Store) or a site a parent allowed and whose
    /// end time has not passed.
    private func isAllowed(_ host: String) -> Bool {
        let now = Date()
        // The configuration copy is read at tunnel start; the App Group copy is
        // read live, so a site a parent allows or removes applies without a
        // tunnel restart.
        let live = NetlockShared.allowedSites.compactMap { entry -> (domain: String, until: Date?)? in
            guard let name = Self.normalise(entry.domain) else { return nil }
            return (domain: name, until: entry.until)
        }
        let active = (allowedSites + live).filter { entry in
            guard let until = entry.until else { return true }
            return until > now
        }
        var name = host
        while true {
            if allowed.contains(name) { return true }
            if active.contains(where: { $0.domain == name }) { return true }
            guard let dot = name.firstIndex(of: ".") else { return false }
            name = String(name[name.index(after: dot)...])
            if name.isEmpty { return false }
        }
    }

    // MARK: - Anti-bypass

    /// The way past a DNS filter is to point the phone at another encrypted
    /// resolver. These hosts are blocked by name, so the result does not depend
    /// on how old the shipped list is. A hard-coded IP address still gets
    /// through — that needs a full tunnel, not a DNS one. VPN vendor sites are
    /// not listed: VPN apps are allowed, and a parent can pause the filter to
    /// use a tailnet.
    static let bypassDomains: Set<String> = [
        // Google
        "dns.google",
        "dns.google.com",
        "dns64.dns.google",
        // Cloudflare
        "cloudflare-dns.com",
        "mozilla.cloudflare-dns.com",
        "one.one.one.one",
        "1dot1dot1dot1.cloudflare-dns.com",
        // Quad9
        "dns.quad9.net",
        "dns9.quad9.net",
        "doh.quad9.net",
        // OpenDNS
        "doh.opendns.com",
        // CleanBrowsing
        "doh.cleanbrowsing.org",
        "dns.cleanbrowsing.org",
        // AdGuard
        "dns.adguard.com",
        "dns.adguard-dns.com",
        "doh.adguard-dns.com",
        // NextDNS
        "dns.nextdns.io",
        "doh.nextdns.io",
        // Mullvad
        "doh.mullvad.net",
        "dns.mullvad.net",
        // Control D
        "doh.controld.com",
        "dns.controld.com",
        // Other public DoH/DoT endpoints
        "doh.libredns.gr",
        "doh.dns.sb",
        "doh.applied-privacy.net",
        "doh.ffmuc.net",
        "doh.digitale-gesellschaft.ch",
        "dnsforge.de",
        "doh.dnsforge.de",
        "dns.alidns.com",
        "doh.alidns.com",
        "doh.pub",
        "dot.pub",
        "doh.360.cn",
        "doh.bunny.net",
        "dns0.eu",
        "zero.dns0.eu",
        "public.dns.iij.jp",
    ]

    // MARK: - Loading

    private static func load(bundle: Bundle, resource: String = "blocklist") -> Set<String> {
        guard let url = bundle.url(forResource: resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }

        var list: Set<String> = []
        list.reserveCapacity(resource == "gambling" ? 20_000 : 100_000)
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            list.insert(trimmed.lowercased())
        }
        return list
    }

    private static func normalise(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }
        if name.hasSuffix(".") { name.removeLast() }
        guard name.contains("."), !name.contains(" ") else { return nil }
        return name
    }
}
