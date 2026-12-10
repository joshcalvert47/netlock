import FamilyControls
import Foundation
import ManagedSettings

/// Wraps the Screen Time APIs. Everything here is system-enforced and survives
/// app termination; nothing is enforced by Netlock's own process.
///
/// Apps and browsers live in separate stores so the two switches are independent
/// while still combining at the system level.
@MainActor
final class ShieldController {
    private let settings = ManagedSettingsStore()
    private let apps = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Apps"))
    private let browsers = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Browsers"))
    private let vpn = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.VPN"))
    private let lockdown = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Lockdown"))

    var authorizationStatus: AuthorizationStatus {
        AuthorizationCenter.shared.authorizationStatus
    }

    func authorize(as member: FamilyControlsMember) async throws {
        try await AuthorizationCenter.shared.requestAuthorization(for: member)
    }

    // MARK: - Adult web filter

    /// System-wide adult filter. `blocked` and `allowed` are each capped at 50
    /// domains by iOS; pass empty sets to use Apple's built-in categories only.
    func applyAdultFilter(blocked: [String], allowed: [String]) {
        let blockedDomains = Set(blocked.prefix(50).map { WebDomain(domain: $0) })
        let allowedDomains = Set(allowed.prefix(50).map { WebDomain(domain: $0) })
        settings.webContent.blockedByFilter = .auto(blockedDomains, except: allowedDomains)
    }

    func clearAdultFilter() {
        settings.webContent.blockedByFilter = nil
    }

    var isAdultFilterOn: Bool {
        settings.webContent.blockedByFilter != nil
    }

    // MARK: - App locks

    func applyApps(_ selection: FamilyActivitySelection) {
        apps.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        apps.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil
            : .specific(selection.categoryTokens)
    }

    func clearApps() {
        apps.shield.applications = nil
        apps.shield.applicationCategories = nil
    }

    var areAppsShielded: Bool {
        apps.shield.applications?.isEmpty == false || apps.shield.applicationCategories != nil
    }

    // MARK: - Browser lock

    /// `bundleIDs` carries the apps Netlock detected itself. Their tokens are
    /// made at apply time rather than stored in the selection, because tokens
    /// encoded in a `FamilyActivitySelection` are not guaranteed to come back
    /// equal on the next launch.
    func applyBrowsers(_ selection: FamilyActivitySelection, bundleIDs: Set<String> = []) {
        let tokens = selection.applicationTokens.union(tokens(for: bundleIDs))
        browsers.shield.applications = tokens.isEmpty ? nil : tokens
        browsers.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil
            : .specific(selection.categoryTokens)
    }

    func clearBrowsers() {
        browsers.shield.applications = nil
        browsers.shield.applicationCategories = nil
    }

    var areBrowsersShielded: Bool {
        browsers.shield.applications?.isEmpty == false
            || browsers.shield.applicationCategories != nil
    }

    // MARK: - VPN apps

    /// VPN apps are shielded for as long as Netlock holds Screen Time access,
    /// because a VPN can take over DNS and silently undo the filtering.
    /// `detected` carries the tokens the installed-app list handed over, so an
    /// app outside the catalogue can still be shielded immediately.
    func applyVPN(
        _ selection: FamilyActivitySelection,
        bundleIDs: Set<String> = [],
        tokens detected: Set<ApplicationToken> = []
    ) {
        let tokens = selection.applicationTokens
            .union(tokens(for: bundleIDs))
            .union(detected)
        vpn.shield.applications = tokens.isEmpty ? nil : tokens
        vpn.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil
            : .specific(selection.categoryTokens)
    }

    func clearVPN() {
        vpn.shield.applications = nil
        vpn.shield.applicationCategories = nil
    }

    var areVPNShielded: Bool {
        vpn.shield.applications?.isEmpty == false
            || vpn.shield.applicationCategories != nil
    }

    // MARK: - Tokens

    private func tokens(for bundleIDs: Set<String>) -> Set<ApplicationToken> {
        Set(bundleIDs.compactMap { Application(bundleIdentifier: $0).token })
    }

    // MARK: - Lockdown

    /// The dead-man switch: while DNS filtering is down, nothing else on the
    /// phone is usable either. Netlock is exempt so the parent can get back in,
    /// and the PIN screen stays reachable through it; Phone, FaceTime and
    /// Messages stay usable too unless a parent turned that off, so an outage
    /// can never stop a child calling home.
    func applyLockdown() {
        // Without our own token the exemption set would be empty and Netlock
        // would shield itself, so the lock stays off rather than locking the
        // parent out of the app.
        guard let own = Bundle.main.bundleIdentifier
            .flatMap({ Application(bundleIdentifier: $0).token })
        else { return }
        var exempt: Set<ApplicationToken> = [own]
        for bundleID in NetlockShared.exemptBundleIDs {
            if let token = Application(bundleIdentifier: bundleID).token {
                exempt.insert(token)
            }
        }
        lockdown.shield.applicationCategories = .all(except: exempt)
        lockdown.shield.applications = nil
    }

    func clearLockdown() {
        lockdown.shield.applicationCategories = nil
        lockdown.shield.applications = nil
    }

    var isLockdownOn: Bool {
        lockdown.shield.applicationCategories != nil
    }

    // MARK: - This app

    func setAppRemovalBlocked(_ blocked: Bool) {
        settings.application.denyAppRemoval = blocked ? true : nil
    }

    var isAppRemovalBlocked: Bool {
        settings.application.denyAppRemoval == true
    }

    /// The same restriction Settings calls "Installing Apps → Don't Allow".
    func setAppInstallsBlocked(_ blocked: Bool) {
        settings.application.denyAppInstallation = blocked ? true : nil
    }

    var isAppInstallsBlocked: Bool {
        settings.application.denyAppInstallation == true
    }
}
