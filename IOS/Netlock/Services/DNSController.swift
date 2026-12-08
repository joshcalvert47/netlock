import Foundation
import NetworkExtension

/// Installs a system-wide encrypted-DNS configuration that points at a public
/// filtering resolver.
///
/// iOS requires the user to switch it on themselves, in Settings, so the app can
/// install, report status, and remove the configuration but can never force it on.
final class DNSController {
    static let shared = DNSController()

    struct Snapshot: Sendable {
        let installed: Bool
        let enabled: Bool
    }

    private let manager = NEDNSSettingsManager.shared()

    func snapshot() async -> Snapshot {
        do {
            try await load()
            return Snapshot(
                installed: manager.dnsSettings != nil,
                enabled: manager.dnsSettings != nil && manager.isEnabled
            )
        } catch {
            return Snapshot(installed: false, enabled: false)
        }
    }

    func install(_ provider: DoHProvider) async throws {
        try await load()
        let settings = NEDNSOverHTTPSSettings(servers: provider.servers)
        settings.serverURL = provider.url
        manager.dnsSettings = settings
        manager.localizedDescription = "Netlock"
        try await save()
    }

    func remove() async throws {
        try await load()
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

    private func load() async throws {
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

    private func save() async throws {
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
}
