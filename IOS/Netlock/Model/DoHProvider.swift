import Foundation

/// A public encrypted-DNS endpoint that already does adult/threat filtering.
/// Netlock does not run its own resolver: the filter VPN asks the provider
/// below over DoH, and only answers locally for names on its own list. The
/// provider is fixed — swapping it changes what gets filtered — so the app
/// picks the one that blocks adult and threat domains and leaves it alone.
struct DoHProvider: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let detail: String
    let url: URL
    let servers: [String]

    static let cloudflareFamily = DoHProvider(
        id: "cloudflare-family",
        name: "Cloudflare for Families",
        detail: "Blocks malware, phishing and adult content at the resolver, on top of Netlock's own list.",
        url: URL(string: "https://family.cloudflare-dns.com/dns-query")!,
        servers: ["1.1.1.3", "1.0.0.3"]
    )

    static let cleanBrowsingFamily = DoHProvider(
        id: "cleanbrowsing-family",
        name: "CleanBrowsing Family",
        detail: "Strictest option: adult content, mixed-content sites, proxy/VPN domains, plus SafeSearch.",
        url: URL(string: "https://doh.cleanbrowsing.org/doh/family-filter/")!,
        servers: ["185.228.168.168", "185.228.169.168"]
    )

    static let adGuardFamily = DoHProvider(
        id: "adguard-family",
        name: "AdGuard Family",
        detail: "Blocks adult content, ads and trackers, and forces SafeSearch.",
        url: URL(string: "https://dns.adguard-dns.com/dns-query")!,
        servers: ["94.140.14.15", "94.140.15.16"]
    )

    static let quad9 = DoHProvider(
        id: "quad9",
        name: "Quad9",
        detail: "Threat-intelligence blocking only. No adult filtering, so pair it with Screen Time.",
        url: URL(string: "https://dns.quad9.net/dns-query")!,
        servers: ["9.9.9.9", "149.112.112.112"]
    )

    /// The resolver Netlock resolves through. Cloudflare for Families blocks
    /// adult content and malware at the resolver, and is the fastest of the
    /// filtered options, so there is nothing for the parent to get wrong.
    static let standard = cloudflareFamily
}
