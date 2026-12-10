import FamilyControls
import Foundation
import ManagedSettings
import NetworkExtension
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
        static let filterVPN = "filterVPNWanted"
        static let tamperLog = "tamperLog"
        static let denyRemoval = "denyAppRemovalWanted"
        static let denyInstalls = "denyAppInstallsWanted"
        static let knownVPNs = "knownVPNBundleIDs"
    }

    private let shields = ShieldController()
    private let tunnel = FilterVPNController.shared
    private let defaults = UserDefaults.standard

    var authorizationStatus: AuthorizationStatus = AuthorizationCenter.shared.authorizationStatus
    let dnsProvider = DoHProvider.standard
    var dnsInstalled = false
    var dnsEnabled = false
    var tunnelConnecting = false
    var safariEnabled: Bool?
    var adultFilterOn = false
    var appsShielded = false
    var browsersShielded = false
    var vpnShielded = false
    var vpnConnected = false
    var lockdownOn = false
    var tamperLog: [TamperEvent] = []
    /// Events the extensions wrote through the App Group, so a takeover that
    /// happened with Netlock closed is still on screen when it next opens.
    var sharedEvents: [NetlockShared.Event] = []
    /// Result of the last canary lookup: proof the filter answered, rather than
    /// a read of what the tunnel claims.
    var canaryResult: CanaryCheck.Result?
    var lastCanaryCheck: Date?
    /// Phone, FaceTime and Messages stay usable while protection is down.
    var keepEssentialsOn = NetlockShared.essentialsOn
    var appRemovalBlocked = false
    var appInstallsBlocked = false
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
    /// One warning per launch is enough when a VPN app's bundle identifier is stale.
    @ObservationIgnored private var warnedUnresolvedVPNs = false
    /// One warning per launch is enough when the tunnel refuses to start.
    @ObservationIgnored private var warnedTunnelFailure = false
    /// One warning per launch is enough when another VPN replaces the tunnel.
    @ObservationIgnored private var warnedTunnelTakeover = false
    /// Backoff for reconnect attempts; reset as soon as the tunnel is back.
    @ObservationIgnored private var recoveryAttempt = 0
    @ObservationIgnored private var recoveryTask: Task<Void, Never>?
    @ObservationIgnored private var tunnelWatch: Task<Void, Never>?
    /// When the filter tunnel was first seen down, so the lockdown waits out a
    /// reconnect instead of flickering on every launch.
    @ObservationIgnored private var tunnelDownSince: Date?
    @ObservationIgnored private var tunnelHeartbeat: Task<Void, Never>?
    @ObservationIgnored private var canaryTask: Task<Void, Never>?
    /// The VPN apps seen on the last refresh, so a newly installed one can be
    /// reported instead of only quietly lowering the score.
    @ObservationIgnored private var previousVPNIDs: Set<String> = []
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
        tamperLog = (try? JSONDecoder().decode(
            [TamperEvent].self,
            from: defaults.data(forKey: Key.tamperLog) ?? Data()
        )) ?? []
        previousVPNIDs = Set(defaults.stringArray(forKey: Key.knownVPNs) ?? [])
        sharedEvents = NetlockShared.events()
        let found = AppDetector.probedInstalled()
        detectedBrowsers = found.filter { $0.kind == .browser }
        detectedVPNs = found.filter { $0.kind == .vpn }
    }

    // MARK: - Derived state

    var isAuthorized: Bool { authorizationStatus == .approved }

    /// Screen Time access was working and has been turned off in Settings. Every
    /// system lock Netlock applies lives behind that access, so this is the one
    /// state where nothing can be enforced at all.
    var isScreenTimeRevoked: Bool {
        !isAuthorized && defaults.bool(forKey: Key.hadAuthorization)
    }

    /// Deletion protection is on unless a parent turned it off with the PIN:
    /// an absent preference means yes, which is what "on by default" needs.
    var denyRemovalWanted: Bool {
        defaults.object(forKey: Key.denyRemoval) as? Bool ?? true
    }

    var denyInstallsWanted: Bool {
        defaults.object(forKey: Key.denyInstalls) as? Bool ?? true
    }

    /// Setup is finished and filtering is not happening. From that point the
    /// phone is locked down until the filter tunnel is actually connected.
    ///
    /// `tunnelConnecting` deliberately does not make this false: the reconnect
    /// that follows a takeover is the moment the lock matters most, and it used
    /// to be exactly what lifted it.
    var isProtectionDown: Bool {
        guard defaults.bool(forKey: "didCompleteOnboarding"),
              defaults.bool(forKey: Key.filterVPN)
        else { return false }
        // Another VPN holds the tunnel slot: filtering is gone right now, no
        // grace period needed.
        if vpnConnected { return true }
        guard !dnsEnabled, !tunnelConnecting else { return false }
        // The configuration itself was taken away.
        if !dnsInstalled { return true }
        guard let tunnelDownSince else { return false }
        // A few seconds of grace so the ordinary reconnect does not flicker the
        // whole phone into lockdown.
        return Date.now.timeIntervalSince(tunnelDownSince) >= 5
    }

    /// The VPN layer is only covered when no VPN app is on the device at all.
    /// Shielding one is a stopgap: its configuration still exists and can be
    /// switched back on, so the honest answer is removal.
    var isVPNLayerActive: Bool {
        isAuthorized && detectedVPNs.isEmpty
    }

    /// 0–100, weighted by how much each layer actually covers.
    var score: Int {
        var value = 0
        if isAuthorized && adultFilterOn { value += 30 }
        if dnsEnabled { value += 20 }
        if safariEnabled == true { value += 20 }
        if appsShielded { value += 10 }
        if browsersShielded { value += 10 }
        if isVPNLayerActive { value += 10 }
        return value
    }

    var activeLayers: Int {
        var count = 0
        if isAuthorized && adultFilterOn { count += 1 }
        if dnsEnabled { count += 1 }
        if safariEnabled == true { count += 1 }
        if appsShielded { count += 1 }
        if browsersShielded { count += 1 }
        if isVPNLayerActive { count += 1 }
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

    /// Another VPN is running. Lookups leave through it and never reach the
    /// filter, and Netlock's own tunnel reports itself disconnected at the same
    /// time, so this is the one case where the DNS layer is bypassed.
    var isDNSBypassed: Bool { vpnConnected }

    var lockedAppsCount: Int {
        appSelection.applicationTokens.count + appSelection.categoryTokens.count
    }
    var blockedBrowsersCount: Int {
        browserSelection.applicationTokens.count + browserSelection.categoryTokens.count
    }
    var vpnAppsCount: Int { detectedVPNs.count }

    /// Detected browsers that are not shielded yet. This is the checklist the
    /// parent has to clear before "Only Safari" means anything.
    var unblockedBrowsers: [DetectedApp] {
        detectedBrowsers.filter { !isBlocked($0) }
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
        let found = await AppDetector.installed()
        detectedBrowsers = found.filter { $0.kind == .browser }
        detectedVPNs = found.filter { $0.kind == .vpn }
        appRemovalBlocked = shields.isAppRemovalBlocked
        appInstallsBlocked = shields.isAppInstallsBlocked
        pinSet = PINStore.shared.isSet
        enforceAppRemovalBlocked()
        enforceAppInstallsBlocked()
        await refreshDNS()
        // Netlock's tunnel *is* the DNS layer, so a tunnel only counts as a
        // bypass when it isn't the one Netlock is running.
        vpnConnected = VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
        safariEnabled = await SafariBlockerController.isEnabled()
        lastRefresh = .now

        trackAuthorization()
        syncVPNShields()
        noteNewVPNApps()
        await runCanaryIfDue()
        sharedEvents = NetlockShared.events()
        Notifier.requestAuthorization()
        startTunnelWatchdog()
        startTunnelHeartbeat()
        resumeFilterVPNIfNeeded()
    }

    private func refreshDNS() async {
        let snapshot = await tunnel.snapshot()
        dnsInstalled = snapshot.installed
        dnsEnabled = snapshot.enabled
        tunnelConnecting = snapshot.connecting
        // Read the takeover here, before the lockdown is decided: a foreign
        // tunnel has to lock the phone in this same pass, not one refresh later.
        vpnConnected = VPNMonitor.isConnected()
            && !snapshot.enabled
            && !snapshot.connecting

        if snapshot.enabled || !defaults.bool(forKey: Key.filterVPN) {
            tunnelDownSince = nil
        } else if !snapshot.connecting, tunnelDownSince == nil {
            tunnelDownSince = .now
        }

        // The on-demand rule is what brings the tunnel back after a reboot or a
        // network change. Nothing in the app can stop another VPN taking the
        // slot, so the rule is re-armed whenever it goes missing.
        if snapshot.installed, !snapshot.onDemand, defaults.bool(forKey: Key.filterVPN) {
            await tunnel.rearmOnDemand()
        }
        updateLockdown()
    }

    /// While protection is set up and the filter VPN is down, the system shields
    /// every other app on the phone. It is cleared the moment the tunnel is back,
    /// or when the parent turns protection off with the PIN — the lock is
    /// applied by Screen Time, not by this process, so quitting the app does not
    /// lift it.
    private func updateLockdown() {
        if isProtectionDown {
            if !shields.isLockdownOn {
                shields.applyLockdown()
                // The same marker the VPN extension writes, so the app can say
                // since when — and who — armed the lock.
                NetlockShared.markLockdownArmed(reason: "The filter VPN was not connected.")
            }
        } else if dnsEnabled, shields.isLockdownOn {
            // Only a connected filter tunnel lifts the lock. Anything else — a
            // reconnect, a launch that has not read the tunnel yet, a revoked
            // configuration — leaves it in place, so force-quitting the app is
            // not a way out.
            shields.clearLockdown()
            NetlockShared.clearLockdownMark()
        }
        lockdownOn = shields.isLockdownOn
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
            recordTamper("Screen Time access was turned off in Settings.")
            NetlockShared.log("revoked", "Screen Time access was turned off in Settings.")
            Notifier.post(
                title: "Screen Time access is off",
                body: "Every lock Netlock applies is paused until access is turned back on."
            )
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
            // VPN apps are blocked, Netlock protects itself from deletion and
            // stops new installs without being asked, so apply all three as soon
            // as access lands.
            enforceAppRemovalBlocked()
            enforceAppInstallsBlocked()
            syncVPNShields()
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

    func setAppRemovalBlocked(_ blocked: Bool) async {
        await perform {
            guard self.isAuthorized else { throw LayerError.notAuthorized }
            self.shields.setAppRemovalBlocked(blocked)
        }
        defaults.set(blocked, forKey: Key.denyRemoval)
        appRemovalBlocked = shields.isAppRemovalBlocked
    }

    /// Netlock protects itself the moment it has Screen Time access, without
    /// waiting to be asked. Turning it off is a PIN decision, so it stays off
    /// only when a parent chose that.
    private func enforceAppRemovalBlocked() {
        guard isAuthorized else { return }
        if denyRemovalWanted, !shields.isAppRemovalBlocked {
            shields.setAppRemovalBlocked(true)
        } else if !denyRemovalWanted, shields.isAppRemovalBlocked {
            shields.setAppRemovalBlocked(false)
        }
        appRemovalBlocked = shields.isAppRemovalBlocked
    }

    func setAppInstallsBlocked(_ blocked: Bool) async {
        await perform {
            guard self.isAuthorized else { throw LayerError.notAuthorized }
            self.shields.setAppInstallsBlocked(blocked)
        }
        defaults.set(blocked, forKey: Key.denyInstalls)
        appInstallsBlocked = shields.isAppInstallsBlocked
    }

    private func enforceAppInstallsBlocked() {
        guard isAuthorized else { return }
        if denyInstallsWanted, !shields.isAppInstallsBlocked {
            shields.setAppInstallsBlocked(true)
        } else if !denyInstallsWanted, shields.isAppInstallsBlocked {
            shields.setAppInstallsBlocked(false)
        }
        appInstallsBlocked = shields.isAppInstallsBlocked
    }

    // MARK: - VPN guard

    /// A VPN can take over DNS, so VPN apps are never optional: every app Netlock
    /// can find is shielded for as long as it holds Screen Time access, and a newly
    /// installed one is picked up on the next refresh. They are released when
    /// access is revoked, so a stale shield can never be left behind.
    private func syncVPNShields() {
        guard isAuthorized else {
            blockedVPNIDs = []
            defaults.removeObject(forKey: Key.blockedVPNIDs)
            if shields.areVPNShielded { shields.clearVPN() }
            vpnShielded = shields.areVPNShielded
            return
        }

        // Only apps the system hands a token for can be shielded. A stale bundle
        // identifier still detects the app, so name it instead of failing silently.
        var resolved: Set<String> = []
        var detectedTokens: Set<ApplicationToken> = []
        var unresolved: [String] = []
        for app in detectedVPNs {
            if let token = AppDetector.token(for: app) {
                resolved.insert(app.bundleID)
                detectedTokens.insert(token)
            } else {
                unresolved.append(app.name)
            }
        }
        blockedVPNIDs = resolved
        defaults.set(Array(resolved), forKey: Key.blockedVPNIDs)

        // Tokens saved by the old picker are still applied: they may cover a VPN
        // app that is not in the catalogue.
        let hasLegacySelection = !vpnSelection.applicationTokens.isEmpty
            || !vpnSelection.categoryTokens.isEmpty

        if resolved.isEmpty && detectedTokens.isEmpty && !hasLegacySelection {
            if shields.areVPNShielded { shields.clearVPN() }
        } else {
            shields.applyVPN(vpnSelection, bundleIDs: resolved, tokens: detectedTokens)
        }
        vpnShielded = shields.areVPNShielded

        if !unresolved.isEmpty, !warnedUnresolvedVPNs {
            warnedUnresolvedVPNs = true
            message = "iOS gave no Screen Time token for \(unresolved.joined(separator: ", ")), so those VPN apps can't be blocked. Update Netlock to try again."
        }
    }

    // MARK: - DNS

    /// Turns the filter VPN on. It is the DNS layer: every app's lookups go
    /// through Netlock's tunnel, and iOS allows no second VPN beside it.
    func installDNS() async {
        isWorking = true
        do {
            try await tunnel.enable(dnsProvider, domains: blockedDomains)
            defaults.set(true, forKey: Key.filterVPN)
        } catch {
            message = error.localizedDescription
        }
        isWorking = false
        await refreshDNS()
        vpnConnected = VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
    }

    func removeDNS() async {
        defaults.set(false, forKey: Key.filterVPN)
        tunnelDownSince = nil
        isWorking = true
        do {
            try await tunnel.remove()
        } catch {
            message = error.localizedDescription
        }
        isWorking = false
        await refreshDNS()
        vpnConnected = VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
        // A PIN-approved shutdown is the one case where the lock comes off
        // without the tunnel being back.
        shields.clearLockdown()
        NetlockShared.clearLockdownMark()
        lockdownOn = shields.isLockdownOn
    }

    /// Backs the switch on the VPN screen, which doubles as the DNS layer.
    func setFilterVPN(_ enabled: Bool) async {
        if enabled {
            await installDNS()
        } else {
            await removeDNS()
        }
    }

    /// Watches the VPN status the system reports. Another VPN app can take the
    /// tunnel's slot at any moment — iOS gives an app no way to forbid that —
    /// so the answer is to listen and ask for the slot straight back.
    private func startTunnelWatchdog() {
        guard tunnelWatch == nil else { return }
        tunnelWatch = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NEVPNStatusDidChange) {
                guard let self, !Task.isCancelled else { return }
                await self.refreshDNS()
                self.vpnConnected = VPNMonitor.isConnected()
                    && !self.dnsEnabled
                    && !self.tunnelConnecting
                self.reportTakeoverIfNeeded()
                self.recoverFilterVPN()
            }
        }
    }

    /// Status notifications cover a normal takeover, but not every way the
    /// tunnel can be pushed aside (a profile installed over ours, or another
    /// VPN reasserting its own connection in a loop). This heartbeat reads the
    /// real status every 20 seconds while the app runs, so the gap is never
    /// more than one beat.
    private func startTunnelHeartbeat() {
        guard tunnelHeartbeat == nil else { return }
        tunnelHeartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, !Task.isCancelled else { return }
                await self.refreshDNS()
                self.vpnConnected = VPNMonitor.isConnected()
                    && !self.dnsEnabled
                    && !self.tunnelConnecting
                self.reportTakeoverIfNeeded()
                self.recoverFilterVPN()
                await self.runCanaryIfDue()
                self.sharedEvents = NetlockShared.events()
            }
        }
    }

    private func reportTakeoverIfNeeded() {
        guard defaults.bool(forKey: Key.filterVPN),
              !dnsEnabled,
              !tunnelConnecting,
              vpnConnected,
              !warnedTunnelTakeover
        else { return }
        warnedTunnelTakeover = true
        recordTamper("Another VPN replaced the filter VPN.")
        message = "Another VPN replaced Netlock and took DNS with it. Netlock is asking iOS for the connection back — accept the prompt to keep filtering."
        Notifier.post(
            title: "Filtering was replaced",
            body: "Another VPN took DNS from Netlock. Open Netlock to take the connection back."
        )
    }

    /// A VPN app installed after setup is shielded the moment it appears, but a
    /// shield is a stopgap — its configuration still exists. Say it out loud
    /// instead of only letting the score drop.
    private func noteNewVPNApps() {
        let found = Set(detectedVPNs.map(\.bundleID))
        let hadBaseline = defaults.object(forKey: Key.knownVPNs) != nil
        let added = hadBaseline ? found.subtracting(previousVPNIDs) : []
        previousVPNIDs = found
        defaults.set(Array(found), forKey: Key.knownVPNs)

        guard !added.isEmpty,
              defaults.bool(forKey: "didCompleteOnboarding") else { return }
        let names = detectedVPNs.filter { added.contains($0.bundleID) }.map(\.name)
        guard !names.isEmpty else { return }
        let detail = "A VPN app was installed: \(names.joined(separator: ", "))."
        recordTamper(detail)
        NetlockShared.log("vpnapp", detail)
        Notifier.post(
            title: "VPN app installed",
            body: "\(names.joined(separator: ", ")) can bypass filtering. It is blocked, but remove it to close the gap."
        )
    }

    /// The canary is the only layer that checks the result instead of the
    /// switch: it looks up hosts only Netlock's own blocklist refuses. If they
    /// resolve, filtering is not happening whatever `NEVPNStatus` says.
    private func runCanaryIfDue() async {
        guard defaults.bool(forKey: Key.filterVPN) else {
            canaryResult = nil
            return
        }
        if let lastCanaryCheck, Date.now.timeIntervalSince(lastCanaryCheck) < 60 { return }
        guard canaryTask == nil else { return }
        lastCanaryCheck = .now
        canaryTask = Task { [weak self] in
            let result = await CanaryCheck.run()
            guard let self else { return }
            self.canaryTask = nil
            let previous = self.canaryResult
            self.canaryResult = result
            guard result == .leaking, previous != .leaking else { return }
            self.recordTamper("Filtering stopped: test sites resolved normally.")
            NetlockShared.log(
                "canary",
                "Test sites resolved normally while the filter VPN was up."
            )
            Notifier.post(
                title: "Filtering is not working",
                body: "Test sites resolved normally, so lookups are bypassing Netlock."
            )
        }
    }

    /// Spaced out so a tunnel the system keeps refusing is not started in a
    /// loop; the first attempt is immediate, because a takeover should be
    /// answered at once.
    private static let recoveryDelays: [TimeInterval] = [0, 3, 10, 30, 120, 300]

    private func resumeFilterVPNIfNeeded() {
        recoverFilterVPN()
    }

    private var shouldRecoverFilterVPN: Bool {
        defaults.bool(forKey: Key.filterVPN)
            && dnsInstalled
            && !dnsEnabled
            && !tunnelConnecting
            && !isWorking
    }

    private func recoverFilterVPN() {
        guard shouldRecoverFilterVPN, recoveryTask == nil else { return }
        let delay = Self.recoveryDelays[min(recoveryAttempt, Self.recoveryDelays.count - 1)]
        recoveryAttempt += 1

        recoveryTask = Task { [weak self] in
            guard let self else { return }
            defer { self.recoveryTask = nil }

            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard self.shouldRecoverFilterVPN else { return }

            do {
                try await self.tunnel.start()
            } catch {
                if !self.warnedTunnelFailure {
                    self.warnedTunnelFailure = true
                    self.message = error.localizedDescription
                }
            }

            await self.refreshDNS()
            self.vpnConnected = VPNMonitor.isConnected()
                && !self.dnsEnabled
                && !self.tunnelConnecting
            if self.dnsEnabled {
                self.recoveryAttempt = 0
                self.warnedTunnelTakeover = false
            }
        }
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
        syncTunnelDomains()
    }

    func removeBlockedDomain(_ domain: String) {
        blockedDomains.removeAll { $0 == domain }
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: [])
        }
        syncTunnelDomains()
    }

    func removeBlockedDomains(at offsets: IndexSet) {
        blockedDomains = blockedDomains.enumerated()
            .filter { !offsets.contains($0.offset) }
            .map(\.element)
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: [])
        }
        syncTunnelDomains()
    }

    /// Extra sites live in the tunnel's configuration too, so they are refused
    /// for every app and not just in Safari.
    private func syncTunnelDomains() {
        guard dnsInstalled else { return }
        let domains = blockedDomains
        Task { try? await tunnel.updateDomains(domains) }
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

    // MARK: - Tamper log

    struct TamperEvent: Identifiable, Hashable, Codable {
        let id: UUID
        let date: Date
        let detail: String
    }

    /// Kept on the device only, newest first, so a parent can see that someone
    /// tried to take the filter off rather than having to take it on faith.
    private func recordTamper(_ detail: String) {
        tamperLog.insert(TamperEvent(id: UUID(), date: .now, detail: detail), at: 0)
        if tamperLog.count > 20 {
            tamperLog.removeLast(tamperLog.count - 20)
        }
        defaults.set(try? JSONEncoder().encode(tamperLog), forKey: Key.tamperLog)
    }

    /// The app's own log plus whatever the extensions wrote through the App
    /// Group, newest first, so one list tells the whole story.
    var events: [TamperEvent] {
        let shared = sharedEvents.map {
            TamperEvent(id: UUID(), date: $0.date, detail: $0.detail)
        }
        return (tamperLog + shared).sorted { $0.date > $1.date }
    }

    func clearTamperLog() {
        tamperLog = []
        sharedEvents = []
        defaults.removeObject(forKey: Key.tamperLog)
        NetlockShared.clearEvents()
    }

    // MARK: - Lockdown exceptions

    /// Phone, FaceTime and Messages stay usable during an outage unless a parent
    /// turns that off. Turning it off restricts more, so it needs no PIN.
    func setKeepEssentials(_ on: Bool) {
        NetlockShared.setEssentialsOn(on)
        keepEssentialsOn = on
        if shields.isLockdownOn { shields.applyLockdown() }
    }

    enum LayerError: Error {
        case notAuthorized
    }
}
