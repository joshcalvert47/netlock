import DeviceActivity
import FamilyControls
import ManagedSettings

/// Runs inside iOS's DeviceActivity machinery rather than in Netlock's process,
/// so the shields are put back on a schedule even when the app is never opened.
///
/// It writes to the same store name the app uses (`Netlock.VPN`), so both paths
/// maintain one set of shields instead of two.
final class ActivityMonitor: DeviceActivityMonitor {
    private let store = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.VPN"))

    /// Keep in sync with `AppDetector.vpns`. The extension has no shared storage
    /// with the app — an App Group would have to be provisioned for both — so
    /// the identifiers live here as well.
    private let vpnBundleIDs = [
        "com.nordvpn.NordVPN",
        "com.expressvpn.ExpressVPN",
        "com.surfshark.vpnclient.ios",
        "ch.protonvpn.ios",
        "net.mullvad.vpn",
        "com.windscribe.vpn",
        "com.ipvanish.IPVanish",
        "com.privateinternetaccess.vpn",
        "com.tunnelbear.ios",
        "com.cyberghostvpn.cyberghost",
        "com.anchorfree.hotspotshield",
        "me.hide.vpn",
        "com.goldenfrog.vyprvpn",
        "net.openvpn.connect.app",
        "com.wireguard.ios",
        "io.tailscale.ipn.ios",
        "com.speedify.speedify",
        "com.psiphon3",
    ]

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        restoreShields()
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        restoreShields()
    }

    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)
        restoreShields()
    }

    private func restoreShields() {
        let tokens = Set(vpnBundleIDs.compactMap { Application(bundleIdentifier: $0).token })
        guard !tokens.isEmpty else { return }
        store.shield.applications = tokens
        // The App Group is what lets this run say something the app can read
        // later: the windows fire with Netlock closed, so a silent repair would
        // otherwise look like nothing happened.
        if let armed = NetlockShared.lockdownArmedAt {
            NetlockShared.log(
                "repair",
                "VPN app shields restored while protection was down since \(armed.formatted(date: .abbreviated, time: .shortened))."
            )
        }
    }
}
