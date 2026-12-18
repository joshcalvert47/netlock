import Foundation
import NetworkExtension

/// Owns Netlock's filter VPN — the packet tunnel that takes every app's DNS.
///
/// The tunnel is installed once and then left on-demand, so iOS keeps it up
/// across reboots and network changes. Only one personal VPN can be active on
/// an iPhone, which is what stops another VPN app from taking DNS away while
/// this one is connected.
@MainActor
final class FilterVPNController {
    static let shared = FilterVPNController()

    /// Must match the extension's bundle identifier and its Info.plist.
    static let providerBundleIdentifier = "com.joshc.Netlock.VPN"
    static let displayName = "Netlock"
    static let extensionName = "NetlockVPN"

    struct Snapshot {
        let installed: Bool
        let enabled: Bool
        let connecting: Bool
        let onDemand: Bool
    }

    enum ControllerError: LocalizedError {
        case simulator
        case extensionMissing(String)
        case rejected(Int)
        case notInstalled

        var errorDescription: String? {
            switch self {
            case .simulator:
                "The filter VPN needs a real iPhone. iOS cannot run a packet tunnel in the simulator."
            case .extensionMissing(let detail):
                "Netlock's VPN extension is missing from this build (\(detail)). Reinstall the app from Xcode on a device."
            case .rejected(let code):
                "iOS rejected the VPN configuration (NEVPNErrorDomain \(code)). The Netlock App ID needs Network Extensions → Packet Tunnel, and the provisioning profile has to be made again after it is enabled."
            case .notInstalled:
                "Turn the filter VPN on first."
            }
        }

        static func map(_ error: Error) -> Error {
            let nsError = error as NSError
            if nsError.domain == "NEVPNErrorDomain" {
                return ControllerError.rejected(nsError.code)
            }
            return error
        }
    }

    /// A site a parent allowed, with an optional end time. Passed to the
    /// extension in the tunnel configuration.
    struct AllowedSiteEntry: Equatable {
        let domain: String
        let until: Date?
    }

    private var cached: NETunnelProviderManager?

    func snapshot() async -> Snapshot {
        guard let manager = try? await load() else {
            return Snapshot(installed: false, enabled: false, connecting: false, onDemand: false)
        }
        let status = manager.connection.status
        return Snapshot(
            installed: true,
            enabled: status == .connected || status == .reasserting,
            connecting: status == .connecting,
            onDemand: manager.isEnabled && manager.isOnDemandEnabled
        )
    }

    /// Installs (or updates) the tunnel and starts it. The parent adds sites
    /// while the tunnel is running, so those are handed to the extension here
    /// rather than through shared storage.
    func enable(
        _ provider: DoHProvider,
        domains: [String],
        allowedSites: [AllowedSiteEntry] = [],
        keywords: [String]
    ) async throws {
        try ensureExtensionIsAvailable()

        do {
            try await install(provider, domains: domains, allowedSites: allowedSites, keywords: keywords)
        } catch {
            // A configuration left behind by an earlier build can be refused as
            // invalid. Drop it and install a clean one before giving up.
            try? await removeConfiguration()
            do {
                try await install(provider, domains: domains, allowedSites: allowedSites, keywords: keywords)
            } catch {
                throw ControllerError.map(error)
            }
        }
    }

    func start() async throws {
        guard let manager = try await load() else { throw ControllerError.notInstalled }
        do {
            try manager.connection.startVPNTunnel()
        } catch {
            throw ControllerError.map(error)
        }
    }

    func remove() async throws {
        try await removeConfiguration()
    }

    /// Stops the tunnel and clears the on-demand rule, but keeps the
    /// configuration. That is what lets a parent hand the one VPN slot to
    /// another app and start filtering again without a new permission prompt.
    func pause() async throws {
        guard let manager = try await load() else { throw ControllerError.notInstalled }
        manager.isOnDemandEnabled = false
        try await save(manager)
        manager.connection.stopVPNTunnel()
        cached = manager
    }

    /// Takes the on-demand rule off while another VPN is allowed to run, so iOS
    /// does not pull the filter tunnel back before the hour is over.
    func suspendOnDemand() async {
        guard let manager = try? await load(), manager.isOnDemandEnabled else { return }
        manager.isOnDemandEnabled = false
        try? await save(manager)
    }

    /// Puts the on-demand rule back if anything turned it off. The rule is what
    /// brings the tunnel back after a reboot or a network change, and it is the
    /// one part of the configuration an app can restore on its own.
    func rearmOnDemand() async {
        guard let manager = try? await load() else { return }

        var changed = false
        if !manager.isEnabled {
            manager.isEnabled = true
            changed = true
        }
        if !manager.isOnDemandEnabled {
            manager.isOnDemandEnabled = true
            manager.onDemandRules = [NEOnDemandRuleConnect()]
            changed = true
        }
        guard changed else { return }
        try? await save(manager)
    }

    /// Hands the sites the parent just added to a running tunnel.
    func updateDomains(_ domains: [String]) async throws {
        guard let manager = try await load(),
              let configuration = manager.protocolConfiguration as? NETunnelProviderProtocol
        else { return }

        var values = configuration.providerConfiguration ?? [:]
        guard (values["domains"] as? [String]) != domains else { return }
        values["domains"] = domains
        configuration.providerConfiguration = values
        manager.protocolConfiguration = configuration
        try await save(manager)
    }

    /// Hands the allowed sites (with their end times) to the tunnel.
    func updateAllowedSites(_ sites: [AllowedSiteEntry]) async throws {
        guard let manager = try await load(),
              let configuration = manager.protocolConfiguration as? NETunnelProviderProtocol
        else { return }

        var values = configuration.providerConfiguration ?? [:]
        values["allowedSites"] = Self.encodeAllowedSites(sites)
        configuration.providerConfiguration = values
        manager.protocolConfiguration = configuration
        try await save(manager)
    }

    private static func encodeAllowedSites(_ sites: [AllowedSiteEntry]) -> [[String: Any]] {
        sites.map { site in
            var entry: [String: Any] = ["domain": site.domain]
            if let until = site.until {
                entry["until"] = until.timeIntervalSince1970 * 1000
            }
            return entry
        }
    }

    /// Hands the keyword list the parent just changed to a running tunnel.
    func updateKeywords(_ keywords: [String]) async throws {
        guard let manager = try await load(),
              let configuration = manager.protocolConfiguration as? NETunnelProviderProtocol
        else { return }

        var values = configuration.providerConfiguration ?? [:]
        guard (values["keywords"] as? [String]) != keywords else { return }
        values["keywords"] = keywords
        configuration.providerConfiguration = values
        manager.protocolConfiguration = configuration
        try await save(manager)
    }

    // MARK: - Installing

    private func install(
        _ provider: DoHProvider,
        domains: [String],
        allowedSites: [AllowedSiteEntry],
        keywords: [String]
    ) async throws {
        let manager = try await load() ?? NETunnelProviderManager()

        let configuration = NETunnelProviderProtocol()
        configuration.providerBundleIdentifier = Self.providerBundleIdentifier
        configuration.serverAddress = provider.url.host ?? "Netlock"
        configuration.providerConfiguration = [
            "dohURL": provider.url.absoluteString,
            "dohHost": provider.url.host ?? "family.cloudflare-dns.com",
            "fallbackDNS": provider.servers.first ?? "1.1.1.3",
            "domains": domains,
            "allowedSites": Self.encodeAllowedSites(allowedSites),
            "keywords": keywords,
        ]

        manager.protocolConfiguration = configuration
        manager.localizedDescription = Self.displayName
        manager.isEnabled = true
        // On-demand connect has no interface conditions, so the tunnel comes
        // back by itself after a reboot or a network change.
        manager.isOnDemandEnabled = true
        manager.onDemandRules = [NEOnDemandRuleConnect()]

        try await save(manager)
        cached = manager

        // The daemon only accepts a start once it has re-read the saved
        // configuration; starting from the object that wrote it can be refused
        // as invalid.
        try await reload(manager)
        try manager.connection.startVPNTunnel()
    }

    private func removeConfiguration() async throws {
        guard let manager = try await load() else { return }
        manager.isOnDemandEnabled = false
        manager.connection.stopVPNTunnel()
        try await removeFromPreferences(manager)
        cached = nil
    }

    /// iOS rejects the configuration outright when the bundled extension is
    /// missing or was renamed, so say that instead of an opaque NEVPN error.
    private func ensureExtensionIsAvailable() throws {
        #if targetEnvironment(simulator)
        throw ControllerError.simulator
        #else
        let appex = Bundle.main.builtInPlugInsURL?
            .appendingPathComponent("\(Self.extensionName).appex")
        guard let appex, FileManager.default.fileExists(atPath: appex.path) else {
            throw ControllerError.extensionMissing("\(Self.extensionName).appex is not in PlugIns")
        }
        guard let bundle = Bundle(url: appex), let identifier = bundle.bundleIdentifier else {
            throw ControllerError.extensionMissing("its Info.plist could not be read")
        }
        guard identifier == Self.providerBundleIdentifier else {
            throw ControllerError.extensionMissing("its identifier is \(identifier)")
        }
        #endif
    }

    // MARK: - Preferences

    private func load() async throws -> NETunnelProviderManager? {
        if let cached { return cached }

        let managers: [NETunnelProviderManager] = try await withCheckedThrowingContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { managers, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: managers ?? [])
                }
            }
        }

        let found = managers.first { manager in
            (manager.protocolConfiguration as? NETunnelProviderProtocol)?
                .providerBundleIdentifier == Self.providerBundleIdentifier
        }
        cached = found
        return found
    }

    private func reload(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.loadFromPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func save(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.saveToPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func removeFromPreferences(_ manager: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            manager.removeFromPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
