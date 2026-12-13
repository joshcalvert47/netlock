import Foundation

/// Proves the filter is working instead of trusting the tunnel's own status.
///
/// The two hosts below are public encrypted-DNS endpoints: Netlock's own list
/// refuses them by name, and Cloudflare for Families resolves them. So a refusal
/// can only have come from our tunnel. If they resolve, lookups are leaving
/// through something else — another VPN, a hard-coded DoH client, or a
/// misinstalled configuration — and the app says so even though `NEVPNStatus`
/// reports connected.
enum CanaryCheck {
    enum Result {
        /// Every canary host was refused: the filter answered.
        case filtered
        /// At least one canary host resolved: lookups are not going through it.
        case leaking
        /// Could not tell, or there is nothing to test on this device.
        case unknown
    }

    private static let hosts = ["dns.google", "one.one.one.one"]

    static func run() async -> Result {
        #if targetEnvironment(simulator)
        // The simulator has no tunnel, so every lookup escapes and the check
        // would always report a leak.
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
        // A control lookup first: if an ordinary host cannot resolve either, the
        // phone is offline and the canary says nothing about filtering.
        guard resolves("apple.com") == true else { return .unknown }

        var answered = false
        for host in hosts {
            if let resolved = resolves(host) {
                answered = answered || resolved
            }
        }
        // `nil` for every host means the queries failed — no network, or the
        // tunnel refused them — which is the filtered case.
        return answered ? .leaking : .filtered
    }

    /// `true` when the host resolves to an address, `false` when the resolver
    /// refuses it, `nil` when the lookup could not be attempted at all.
    private static func resolves(_ host: String) -> Bool? {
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
            if status == EAI_NONAME || status == EAI_NODATA || status == EAI_FAIL {
                return false
            }
            return nil
        }
        freeaddrinfo(info)
        return true
    }
}

extension CanaryCheck.Result: Equatable {}
