import FamilyControls
import Foundation
import ManagedSettings
import Observation

/// Single source of truth for the protection layers. Every value shown in the
/// UI is read back from the system, never from "we configured it once".
@MainActor
@Observable
final class ProtectionModel {
    private enum Key {
        static let apps = "appShieldSelection"
        static let browsers = "browserShieldSelection"
        static let vpn = "vpnShieldSelection"
        static let blockedDomains = "blockedDomains"
        static let blockedBrowserIDs = "blockedBrowserBundleIDs"
        static let blockedVPNIDs = "blockedVPNBundleIDs"
        static let hadAuthorization = "hadScreenTimeAuthorization"
    }

    private let shields = ShieldController()
    private let defaults = UserDefaults.standard

    var authorizationStatus: AuthorizationStatus = AuthorizationCenter.shared.authorizationStatus
    let dnsProvider = DoHProvider.standard
    var dnsInstalled = false
    var dnsEnabled = false
    var safariEnabled: Bool?
    var adultFilterOn = false
    var appsShielded = false
    var browsersShielded = false
    var vpnShielded = false
    var vpnConnected = false
    var appRemovalBlocked = false
    var detectedBrowsers: [DetectedApp] = []
    var detectedVPNs: [DetectedApp] = []
    var blockedBrowserIDs: Set<String>
    var blockedVPNIDs: Set<String>
    var appSelection: FamilyActivitySelection
    var browserSelection: FamilyActivitySelection
    var vpnSelection: FamilyActivitySelection
    var blockedDomains: [String]
    var pinSet = PINStore.shared.isSet

    var message: String?

    /// Re-reads the Screen Time status when Family Controls answers
    /// `.notDetermined` while it reconnects at launch.
    @ObservationIgnored private var authorizationRecheck: Task<Void, Never>?
    var isWorking = false
    var isRefreshing = false
    var lastRefresh: Date?

    init() {
        blockedDomains = defaults.stringArray(forKey: Key.blockedDomains) ?? []
        blockedBrowserIDs = Set(defaults.stringArray(forKey: Key.blockedBrowserIDs) ?? [])
        blockedVPNIDs = Set(defaults.stringArray(forKey: Key.blockedVPNIDs) ?? [])
        // "shieldSelection" is the key used before apps and browsers were split.
        appSelection = Self.decodeSelection(
            defaults.data(forKey: Key.apps) ?? defaults.data(forKey: "shieldSelection")
        )
        browserSelection = Self.decodeSelection(defaults.data(forKey: Key.browsers))
        vpnSelection = Self.decodeSelection(defaults.data(forKey: Key.vpn))
        let found = AppDetector.installed()
        detectedBrowsers = found.filter { $0.kind == .browser }
        detectedVPNs = found.filter { $0.kind == .vpn }
    }

    // MARK: - Derived state

    var isAuthorized: Bool { authorizationStatus == .approved }

    /// 0–100, weighted by how much each layer actually covers.
    var score: Int {
        var value = 0
        if isAuthorized && adultFilterOn { value += 30 }
        if dnsEnabled && !vpnConnected { value += 20 }
        if safariEnabled == true { value += 20 }
        if appsShielded { value += 10 }
        if browsersShielded { value += 10 }
        if vpnShielded { value += 10 }
        return value
    }

    var activeLayers: Int {
        var count = 0
        if isAuthorized && adultFilterOn { count += 1 }
        if dnsEnabled && !vpnConnected { count += 1 }
        if safariEnabled == true { count += 1 }
        if appsShielded { count += 1 }
        if browsersShielded { count += 1 }
        if vpnShielded { count += 1 }
        return count
    }

    var summary: String {
        switch score {
        case 90...: "Fully protected"
        case 60..<90: "Mostly protected"
        case 25..<60: "Partly protected"
        case 1..<25: "At risk"
        default: "Not protected"
        }
    }

    /// A connected VPN resolves through its own servers, so encrypted DNS stops
    /// filtering even though the configuration is still installed and on.
    var isDNSBypassed: Bool { dnsEnabled && vpnConnected }

    var lockedAppsCount: Int {
        appSelection.applicationTokens.count + appSelection.categoryTokens.count
    }
    var blockedBrowsersCount: Int {
        browserSelection.applicationTokens.count + browserSelection.categoryTokens.count
    }
    var vpnAppsCount: Int {
        vpnSelection.applicationTokens.count + vpnSelection.categoryTokens.count
    }

    /// Detected browsers that are not shielded yet. This is the checklist the
    /// parent has to clear before "Only Safari" means anything.
    var unblockedBrowsers: [DetectedApp] {
        detectedBrowsers.filter { !isBlocked($0) }
    }

    var unblockedVPNs: [DetectedApp] {
        detectedVPNs.filter { !isVPNBlocked($0) }
    }

    func isBlocked(_ app: DetectedApp) -> Bool {
        guard browsersShielded else { return false }
        return blockedBrowserIDs.contains(app.bundleID) || isSelected(app, in: browserSelection)
    }

    func isVPNBlocked(_ app: DetectedApp) -> Bool {
        guard vpnShielded else { return false }
        return blockedVPNIDs.contains(app.bundleID) || isSelected(app, in: vpnSelection)
    }

    private func isSelected(_ app: DetectedApp, in selection: FamilyActivitySelection) -> Bool {
        guard let token = AppDetector.token(for: app) else { return false }
        return selection.applicationTokens.contains(token)
    }

    /// Blocks every browser found on the iPhone in one step. The bundle IDs are
    /// kept beside the system picker's selection because tokens read back out of
    /// a stored `FamilyActivitySelection` don't compare equal to freshly made
    /// ones, which made the list look unchanged after tapping the button.
    func blockDetectedBrowsers() {
        let apps = detectedBrowsers
        guard !apps.isEmpty else { return }
        var selection = browserSelection
        var unresolved: [String] = []
        for app in apps {
            blockedBrowserIDs.insert(app.bundleID)
            if let token = AppDetector.token(for: app) {
                selection.applicationTokens.insert(token)
            } else {
                unresolved.append(app.name)
            }
        }
        defaults.set(Array(blockedBrowserIDs), forKey: Key.blockedBrowserIDs)
        saveBrowserSelection(selection)
        Task {
            if !browsersShielded { await setBrowsersLocked(true) }
            // No success alert: it would be raised by the root view while setup is
            // on screen, which tears the setup down. The list already flips every
            // row to Blocked, so only an unresolved token needs saying out loud.
            if !unresolved.isEmpty {
                message = "iOS gave no Screen Time token for \(unresolved.joined(separator: ", ")). Pick those in the browser picker instead."
            }
        }
    }

    func blockDetectedVPNs() {
        let apps = detectedVPNs
        guard !apps.isEmpty else { return }
        var selection = vpnSelection
        var unresolved: [String] = []
        for app in apps {
            blockedVPNIDs.insert(app.bundleID)
            if let token = AppDetector.token(for: app) {
                selection.applicationTokens.insert(token)
            } else {
                unresolved.append(app.name)
        }
        }
        defaults.set(Array(blockedVPNIDs), forKey: Key.blockedVPNIDs)
        saveVPNSelection(selection)
        if !unresolved.isEmpty {
            message = "iOS gave no Screen Time token for \(unresolved.joined(separator: ", ")). Pick those in the VPN picker instead."
        }
    }

    // MARK: - Refresh

    func reload() async {
        isRefreshing = true
        await refresh()
        isRefreshing = false
    }

    func refresh() async {
        applyAuthorization(shields.authorizationStatus)
        adultFilterOn = shields.isAdultFilterOn
        appsShielded = shields.areAppsShielded
        browsersShielded = shields.areBrowsersShielded
        vpnShielded = shields.areVPNShielded
        vpnConnected = VPNMonitor.isConnected()
        let found = AppDetector.installed()
        detectedBrowsers = found.filter { $0.kind == .browser }
        detectedVPNs = found.filter { $0.kind == .vpn }
        appRemovalBlocked = shields.isAppRemovalBlocked
        pinSet = PINStore.shared.isSet
        await refreshDNS()
        safariEnabled = await SafariBlockerController.isEnabled()
        lastRefresh = .now

        trackAuthorization()
        syncVPNShields()
    }

    private func refreshDNS() async {
        let snapshot = await DNSController.shared.snapshot()
        dnsInstalled = snapshot.installed
        dnsEnabled = snapshot.enabled
    }

    func dismissMessage() {
        message = nil
    }

    /// Family Controls answers `.notDetermined` for a moment while its daemon
    /// reconnects — most visibly on the first launch after an update or a force
    /// quit. That is not a revocation, so the last known answer is kept and a
    /// fresh read is taken a moment later instead of warning the parent.
    private func applyAuthorization(_ status: AuthorizationStatus) {
        if status == .notDetermined, defaults.bool(forKey: Key.hadAuthorization) {
            recheckAuthorization()
            return
        }
        authorizationStatus = status
    }

    private func recheckAuthorization() {
        guard authorizationRecheck == nil else { return }
        authorizationRecheck = Task { [weak self] in
            // Six short reads over ~1.5s: enough for the daemon to answer after
            // an update, without ever leaving the screen stuck on a stale value.
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                let status = AuthorizationCenter.shared.authorizationStatus
                guard status != .notDetermined else { continue }
                self.authorizationRecheck = nil
                self.authorizationStatus = status
                self.trackAuthorization()
                return
            }
            self?.authorizationRecheck = nil
        }
    }

    /// Screen Time access can be revoked in Settings. Say so instead of letting
    /// every layer quietly report "off" — but only once the system says
    /// `.denied`, never for a status that is merely still loading.
    private func trackAuthorization() {
        if isAuthorized {
            defaults.set(true, forKey: Key.hadAuthorization)
        } else if authorizationStatus == .denied,
                  defaults.bool(forKey: Key.hadAuthorization) {
            defaults.set(false, forKey: Key.hadAuthorization)
            message = "Screen Time access was turned off in Settings. Turn it back on to keep protection active."
        }
    }

    // MARK: - Screen Time

    func authorize(as member: FamilyControlsMember) async {
        await perform {
            try await self.shields.authorize(as: member)
        }
        authorizationStatus = shields.authorizationStatus
        if isAuthorized {
            defaults.set(true, forKey: Key.hadAuthorization)
        }
    }

    func setAdultFilter(_ enabled: Bool) async {
        await perform {
            if enabled {
                guard self.isAuthorized else { throw LayerError.notAuthorized }
                self.shields.applyAdultFilter(blocked: self.blockedDomains, allowed: [])
            } else {
                self.shields.clearAdultFilter()
            }
        }
        adultFilterOn = shields.isAdultFilterOn
    }

    func setAppsLocked(_ enabled: Bool) async {
        guard !enabled || !appSelection.applicationTokens.isEmpty
                || !appSelection.categoryTokens.isEmpty else {
            message = "Choose at least one app first."
            return
        }
        await perform {
            if enabled {
                guard self.isAuthorized else { throw LayerError.notAuthorized }
                self.shields.applyApps(self.appSelection)
            } else {
                self.shields.clearApps()
            }
        }
        appsShielded = shields.areAppsShielded
    }

    func setBrowsersLocked(_ enabled: Bool) async {
        let hasSelection = !browserSelection.applicationTokens.isEmpty
            || !browserSelection.categoryTokens.isEmpty
        guard !enabled || hasSelection || !blockedBrowserIDs.isEmpty else {
            message = "Choose the browsers to block first."
            return
        }
        await perform {
            if enabled {
                guard self.isAuthorized else { throw LayerError.notAuthorized }
                self.shields.applyBrowsers(
                    self.browserSelection,
                    bundleIDs: self.blockedBrowserIDs
                )
            } else {
                self.shields.clearBrowsers()
            }
        }
        browsersShielded = shields.areBrowsersShielded
    }

    func saveAppSelection(_ selection: FamilyActivitySelection) {
        appSelection = selection
        defaults.set(try? PropertyListEncoder().encode(selection), forKey: Key.apps)
        if appsShielded {
            shields.applyApps(selection)
            appsShielded = shields.areAppsShielded
        }
    }

    func saveBrowserSelection(_ selection: FamilyActivitySelection) {
        browserSelection = selection
        defaults.set(try? PropertyListEncoder().encode(selection), forKey: Key.browsers)
        if browsersShielded {
            shields.applyBrowsers(selection, bundleIDs: blockedBrowserIDs)
            browsersShielded = shields.areBrowsersShielded
        }
    }

    func saveVPNSelection(_ selection: FamilyActivitySelection) {
        vpnSelection = selection
        defaults.set(try? PropertyListEncoder().encode(selection), forKey: Key.vpn)
        syncVPNShields()
    }

    func setAppRemovalBlocked(_ blocked: Bool) async {
        await perform {
            guard self.isAuthorized else { throw LayerError.notAuthorized }
            self.shields.setAppRemovalBlocked(blocked)
        }
        appRemovalBlocked = shields.isAppRemovalBlocked
    }

    // MARK: - VPN guard

    /// A VPN can take over DNS, so selected VPN apps stay blocked for as long as
    /// Netlock holds Screen Time access. They are released when the selection is
    /// emptied or access is revoked, so a stale shield can never be left behind.
    private func syncVPNShields() {
        let hasSelection = !vpnSelection.applicationTokens.isEmpty
            || !vpnSelection.categoryTokens.isEmpty

        if isAuthorized && (hasSelection || !blockedVPNIDs.isEmpty) {
            shields.applyVPN(vpnSelection, bundleIDs: blockedVPNIDs)
        } else if shields.areVPNShielded {
            shields.clearVPN()
        }
        vpnShielded = shields.areVPNShielded
    }

    // MARK: - DNS

    func installDNS() async {
        guard isAuthorized else {
            message = "Allow Screen Time access before turning on DNS protection."
            return
        }
        await perform {
            try await DNSController.shared.install(self.dnsProvider)
        }
        await refreshDNS()
        syncVPNShields()
    }

    func removeDNS() async {
        await perform {
            try await DNSController.shared.remove()
        }
        await refreshDNS()
        syncVPNShields()
    }

    // MARK: - Safari

    func reloadSafari() async {
        do {
            try await SafariBlockerController.reload()
        } catch {
            message = "Safari couldn't load the rules. Turn Netlock on under Safari Extensions first, then try again."
        }
        safariEnabled = await SafariBlockerController.isEnabled()
    }

    // MARK: - Extra blocked sites

    func addBlockedDomain(_ raw: String) {
        let domain = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/")
            .first
            .map(String.init) ?? ""
        guard domain.contains("."), !blockedDomains.contains(domain), blockedDomains.count < 50 else {
            return
        }
        blockedDomains.append(domain)
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: [])
        }
    }

    func removeBlockedDomain(_ domain: String) {
        blockedDomains.removeAll { $0 == domain }
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: [])
        }
    }

    func removeBlockedDomains(at offsets: IndexSet) {
        blockedDomains = blockedDomains.enumerated()
            .filter { !offsets.contains($0.offset) }
            .map(\.element)
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: [])
        }
    }

    // MARK: - Helpers

    private func perform(_ work: () async throws -> Void) async {
        isWorking = true
        do {
            try await work()
        } catch LayerError.notAuthorized {
            message = "Allow Screen Time access before changing this."
        } catch {
            message = error.localizedDescription
        }
        isWorking = false
    }

    private static func decodeSelection(_ data: Data?) -> FamilyActivitySelection {
        guard let data,
              let selection = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data)
        else {
            return FamilyActivitySelection()
        }
        return selection
    }

    enum LayerError: Error {
        case notAuthorized
    }
}
