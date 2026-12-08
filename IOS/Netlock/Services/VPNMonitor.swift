import CFNetwork
import Foundation

/// Detects an active VPN tunnel.
///
/// iOS has no public API that reports a VPN connection and, without supervision
/// or MDM, no API that prevents one. The system proxy settings do list every
/// active network interface, tunnels included, which is the only unentitled way
/// to notice that a VPN is running and has taken DNS away from the filter.
enum VPNMonitor {
    private static let tunnelPrefixes = ["utun", "ipsec", "ppp", "tap", "tun"]

    static func isConnected() -> Bool {
        #if targetEnvironment(simulator)
        // The simulator shares the Mac's tunnel interfaces, so this would always
        // report a VPN that isn't there.
        return false
        #else
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue()
                as? [String: Any],
              let scoped = settings["__SCOPED__"] as? [String: Any]
        else {
            return false
        }

        return scoped.keys.contains { interface in
            let name = interface.lowercased()
            return tunnelPrefixes.contains { name.hasPrefix($0) }
        }
        #endif
    }
}
