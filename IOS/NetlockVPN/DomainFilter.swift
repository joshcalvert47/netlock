import Foundation

/// Suffix blocklist shipped inside the extension. A name is blocked when it or
/// any parent domain is listed, so "example.com" also covers "a.b.example.com".
struct DomainFilter {
    private let domains: Set<String>
    /// Names that must never be blocked, whatever the list says. The tunnel's
    /// own resolver lives here: blocking the resolver's domain would break the
    /// encrypted lookups the tunnel depends on.
    private let allowed: Set<String>
    /// Built-in keywords plus the parent's words. A name that holds one is
    /// refused even when the domain itself is not on the list.
    private let keywords: [String]

    init(domains: Set<String>, allowed: Set<String> = [], keywords: [String] = []) {
        self.domains = domains
        self.allowed = allowed
        self.keywords = keywords
    }

    /// `extra` carries the sites the parent added in the app. They are passed
    /// in each time the tunnel starts, so the extension never needs to read the
    /// app's storage — and never needs an App Group to do it.
    init(
        bundle: Bundle,
        extra: [String] = [],
        allowed: [String] = [],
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
        self.allowed = Set(allowed.compactMap(Self.normalise))
        self.keywords = keywords
    }

    var count: Int { domains.count }

    func blocks(_ host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        guard !name.isEmpty else { return false }

        // The allowed name still wins, so the tunnel's own resolver stays
        // reachable even if a keyword matches part of its name.
        if !allowed.contains(name), NetlockShared.hostContainsKeyword(name, keywords: keywords) {
            return true
        }

        while true {
            // An allowed name wins over a blocked parent: allowing
            // "family.cloudflare-dns.com" must survive "cloudflare-dns.com"
            // being on the public-DoH list.
            if allowed.contains(name) { return false }
            if domains.contains(name) { return true }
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

    private static func load(bundle: Bundle) -> Set<String> {
        guard let url = bundle.url(forResource: "blocklist", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }

        var list: Set<String> = []
        list.reserveCapacity(100_000)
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
