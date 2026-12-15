import FamilyControls
import Foundation
import ManagedSettings
import NetworkExtension

/// Netlock's VPN. It is not a tunnel to a remote network: it takes DNS away
/// from every app, answers the names on the blocklist itself, and resolves the
/// rest over encrypted DNS. That is the one thing a VPN can do on an iPhone
/// that an app cannot do on its own — and it means a second VPN can never run
/// at the same time, because iOS only allows one active tunnel.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    /// A reserved address (RFC 2544 benchmarking range) so the tunnel's DNS
    /// server can never collide with something on the real network.
    private static let serverAddress = "198.18.0.2"
    private static let clientAddress = "198.18.0.1"

    private var proxy: DNSProxy?

    /// Same store name the app uses, so both paths maintain one shield.
    private let lockdown = ManagedSettingsStore(
        named: ManagedSettingsStore.Name("Netlock.Lockdown")
    )

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let configuration = (protocolConfiguration as? NETunnelProviderProtocol)?
            .providerConfiguration ?? [:]

        let endpoint = (configuration["dohURL"] as? String)
            .flatMap(URL.init(string:))
            ?? URL(string: "https://family.cloudflare-dns.com/dns-query")!
        let dohHost = configuration["dohHost"] as? String ?? "family.cloudflare-dns.com"
        let fallback = configuration["fallbackDNS"] as? String ?? "1.1.1.3"
        let extraDomains = configuration["domains"] as? [String] ?? []
        // Built-in words plus the parent's words. Older configurations have no
        // keyword list, so the App Group copy is the fallback.
        let keywords = configuration["keywords"] as? [String] ?? NetlockShared.allKeywords

        let address = IPv4Packet.address(fallback) ?? IPv4Packet.address("1.1.1.3")!
        // The tunnel's own resolver is allowed through: it is answered locally
        // by DNSProxy, and blocking it would break encrypted lookups.
        let filter = DomainFilter(
            bundle: .main,
            extra: extraDomains,
            allowed: [dohHost],
            keywords: keywords
        )
        let upstream = DNSUpstream(endpoint: endpoint, fallbackAddress: fallback)
        let proxy = DNSProxy(upstream: upstream, dohHost: dohHost, dohAddress: address)
        self.proxy = proxy

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: Self.clientAddress)
        settings.mtu = 1400

        let ipv4 = NEIPv4Settings(
            addresses: [Self.clientAddress],
            subnetMasks: ["255.255.255.0"]
        )
        // Only the DNS server's address is routed into the tunnel. All other
        // traffic keeps its normal path, so the filter costs no throughput.
        ipv4.includedRoutes = [
            NEIPv4Route(destinationAddress: "198.18.0.0", subnetMask: "255.255.255.0")
        ]
        settings.ipv4Settings = ipv4
        let dns = NEDNSSettings(servers: [Self.serverAddress])
        // This is a split tunnel: the default route stays outside, so iOS only
        // sends lookups to this resolver when it is the default match domain.
        // Without this, every query keeps using the physical network's DNS and
        // the filter never sees a packet, even while the tunnel reports
        // connected — which is exactly what the leak check calls a bypass.
        dns.matchDomains = [""]
        settings.dnsSettings = dns

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else {
                completionHandler(error)
                return
            }
            guard error == nil else {
                self.proxy = nil
                completionHandler(error)
                return
            }
            proxy.start(flow: self.packetFlow, filter: filter)
            // Filtering is back, so the dead-man switch comes off even if the
            // app never gets a chance to run.
            self.clearLockdown()
            completionHandler(nil)
        }
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        proxy?.stop()
        proxy = nil
        // A pause is deliberate: the parent gave the VPN slot away, so the lock
        // must not come on. Anything else — another VPN, a removed
        // configuration — arms it here, because iOS stops this tunnel with
        // Netlock suspended and the app cannot react in time.
        if !NetlockShared.isPaused {
            armLockdown()
            // Through the App Group, so the app can show when filtering stopped
            // and why, even if that was hours ago with the app closed.
            NetlockShared.markLockdownArmed(reason: Self.describe(reason))
        }
        completionHandler()
    }

    // MARK: - Dead-man switch

    /// Shields every app except Netlock and the essentials a parent chose to keep
    /// available. Netlock stays exempt so the parent can open it and enter the PIN.
    private func armLockdown() {
        guard let netlock = Application(bundleIdentifier: "com.joshc.Netlock").token else {
            return
        }
        var exempt: Set<ApplicationToken> = [netlock]
        for bundleID in NetlockShared.exemptBundleIDs {
            if let token = Application(bundleIdentifier: bundleID).token {
                exempt.insert(token)
            }
        }
        lockdown.shield.applicationCategories = .all(except: exempt)
        lockdown.shield.applications = nil
    }

    private func clearLockdown() {
        lockdown.shield.applicationCategories = nil
        lockdown.shield.applications = nil
        NetlockShared.clearLockdownMark()
    }

    /// Why iOS stopped the tunnel, in words a parent can act on.
    private static func describe(_ reason: NEProviderStopReason) -> String {
        switch reason {
        case .userInitiated:
            return "The filter VPN was turned off."
        case .providerDisabled:
            return "The filter VPN was disabled in Settings."
        case .configurationFailed:
            return "The filter VPN configuration was removed or changed."
        case .providerFailed:
            return "iOS could not keep the filter VPN running."
        case .userLogout, .userSwitch:
            return "The iPhone session ended, which stopped the filter VPN."
        default:
            return "The filter VPN stopped unexpectedly."
        }
    }
}
