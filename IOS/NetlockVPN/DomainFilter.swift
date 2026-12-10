import Foundation

/// Suffix blocklist shipped inside the extension. A name is blocked when it or
/// any parent domain is listed, so "example.com" also covers "a.b.example.com".
struct DomainFilter {
    private let domains: Set<String>

    init(domains: Set<String>) {
        self.domains = domains
    }

    /// `extra` carries the sites the parent added in the app. They are passed
    /// in each time the tunnel starts, so the extension never needs to read the
    /// app's storage — and never needs an App Group to do it.
    init(bundle: Bundle, extra: [String] = []) {
        var list = Self.load(bundle: bundle)
        for raw in extra {
            if let name = Self.normalise(raw) {
                list.insert(name)
            }
        }
        self.domains = list
    }

    var count: Int { domains.count }

    func blocks(_ host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        guard !name.isEmpty else { return false }

        while true {
            if domains.contains(name) { return true }
            guard let dot = name.firstIndex(of: ".") else { return false }
            name = String(name[name.index(after: dot)...])
            if name.isEmpty { return false }
        }
    }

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
