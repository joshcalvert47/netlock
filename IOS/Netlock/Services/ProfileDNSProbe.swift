import Foundation

/// Checks whether system lookups are being filtered without the tunnel, for
/// example by the installed Netlock DNS configuration profile.
///
/// iOS has no public API that lists installed configuration profiles, so this
/// checks the answer instead. Cloudflare for Families answers blocked adult
/// hosts with `0.0.0.0`, while an unfiltered resolver returns real addresses.
/// The probe also looks up the Worker's marker name: Netlock's resolver answers
/// it with `0.0.0.0`, which proves the profile uses the Netlock DNS endpoint
/// and applies the phone's custom rules and bundled list.
enum ProfileDNSProbe {
    enum Result: Equatable {
        /// A filtering resolver answered. `worker` is true when it was
        /// Netlock's own resolver on the Worker, which also blocks the bundled
        /// list and the leak-check hosts.
        case active(worker: Bool)
        /// Test hosts resolved to real addresses: DNS is not filtered.
        case inactive
        /// Offline, or no usable answer.
        case unknown

        var isActive: Bool {
            if case .active = self { return true }
            return false
        }
    }

    /// Hosts that Cloudflare for Families blocks with `0.0.0.0` and that
    /// unfiltered public DNS resolves normally.
    private static let hosts = ["pornhub.com", "xvideos.com", "redtube.com"]

    /// Name only the Worker's DNS endpoint answers with `0.0.0.0`.
    private static let markerHost = "netlock-profile.netlock.invalid"

    static func run() async -> Result {
        #if targetEnvironment(simulator)
        // The simulator uses the Mac's DNS, which says nothing about the phone.
        return .unknown
        #else
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: verdict())
            }
        }
        #endif
    }

    private static func verdict() -> Result {
        guard let control = lookup("apple.com"), control.contains(where: { !$0.isZero }) else {
            return .unknown
        }

        let worker = lookup(markerHost)?.contains(where: \.isZero) ?? false

        var blocked = false
        for host in hosts {
            guard let addresses = lookup(host) else { continue }
            if addresses.isEmpty || addresses.contains(where: \.isZero) {
                blocked = true
            } else {
                // A real address came back, so lookups are not filtered.
                return .inactive
            }
        }
        return blocked ? .active(worker: worker) : .unknown
    }

    private struct Address {
        let isZero: Bool
    }

    /// Addresses for `host`, an empty list when the resolver refused the name,
    /// or nil when the lookup could not be attempted.
    private static func lookup(_ host: String) -> [Address]? {
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var info: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, "443", &hints, &info)
        guard status == 0 else {
            switch status {
            case EAI_NONAME, EAI_NODATA, EAI_FAIL:
                return []
            default:
                return nil
            }
        }
        defer { freeaddrinfo(info) }

        var out: [Address] = []
        var cursor = info
        while let item = cursor {
            if let addr = item.pointee.ai_addr {
                let family = item.pointee.ai_family
                if family == AF_INET {
                    let value = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        $0.pointee.sin_addr.s_addr
                    }
                    out.append(Address(isZero: value == 0))
                } else if family == AF_INET6 {
                    let bytes = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                        withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
                    }
                    out.append(Address(isZero: bytes.allSatisfy { $0 == 0 }))
                }
            }
            cursor = item.pointee.ai_next
        }
        return out
    }
}
