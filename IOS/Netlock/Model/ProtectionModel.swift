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
        static let blockedDomains = "blockedDomains"
        static let blockedBrowserIDs = "blockedBrowserBundleIDs"
        static let hadAuthorization = "hadScreenTimeAuthorization"
        static let filterVPN = "filterVPNWanted"
        static let tamperLog = "tamperLog"
        static let denyRemoval = "denyAppRemovalWanted"
        static let denyInstalls = "denyAppInstallsWanted"
        static let paused = "filterVPNPaused"
        static let screenTimePasscode = "screenTimePasscodeConfirmed"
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
    var blockedBrowserIDs: Set<String>
    var appSelection: FamilyActivitySelection
    var browserSelection: FamilyActivitySelection
    var blockedDomains: [String]
    /// Words the parent added to the built-in keyword list.
    var userKeywords: [String]
    var pinSet = PINStore.shared.isSet
    /// The parent says a Screen Time passcode is set. iOS has no API to read
    /// this, so it is a confirmation, not a check. Without that passcode the
    /// Screen Time switch in Settings can be turned off by anyone holding the
    /// phone, which also lifts app-removal protection.
    var screenTimePasscodeConfirmed = false
    /// The parent handed the one VPN slot to another app (Tailscale, say).
    /// Nothing is filtered or locked while this is true: the dead-man switch is
    /// off on purpose, and only the PIN can set it.
    var filterPaused: Bool

    var message: String?

    /// Re-reads the Screen Time status when Family Controls answers
    /// `.notDetermined` while it reconnects at launch.
    @ObservationIgnored private var authorizationRecheck: Task<Void, Never>?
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
    var isWorking = false
    var isRefreshing = false

    /// Family Controls answers `.denied` for a moment on a cold start, before the
    /// daemon answers properly. That is not a revocation, so the warning screen
    /// reads this flag instead, and the flag only turns on when a second read a
    /// second later still says `.denied`.
    var accessRevoked = false
    /// True once one read has finished, so a screen drawn during launch can hold
    /// back its "access is off" card until there is an answer to show.
    var hasLoaded = false
    private var accessCheck: Task<Void, Never>?
    var lastRefresh: Date?

    init() {
        blockedDomains = defaults.stringArray(forKey: Key.blockedDomains) ?? []
        userKeywords = NetlockShared.userKeywords
        blockedBrowserIDs = Set(defaults.stringArray(forKey: Key.blockedBrowserIDs) ?? [])
        filterPaused = defaults.bool(forKey: Key.paused)
        // "shieldSelection" is the key used before apps and browsers were split.
        appSelection = Self.decodeSelection(
            defaults.data(forKey: Key.apps) ?? defaults.data(forKey: "shieldSelection")
        )
        browserSelection = Self.decodeSelection(defaults.data(forKey: Key.browsers))
        screenTimePasscodeConfirmed = defaults.bool(forKey: Key.screenTimePasscode)
        tamperLog = (try? JSONDecoder().decode(
            [TamperEvent].self,
            from: defaults.data(forKey: Key.tamperLog) ?? Data()
        )) ?? []
        sharedEvents = NetlockShared.events()
        detectedBrowsers = AppDetector.probedInstalled()
    }

    // MARK: - Derived state

    /// iOS 26.4 answers `.approvedWithDataAccess` when the parent also allows
    /// app and usage data. That is a wider grant, not a narrower one, so both
    /// approved states count as access.
    var isAuthorized: Bool {
        if authorizationStatus == .approved { return true }
        if #available(iOS 26.4, *), authorizationStatus == .approvedWithDataAccess { return true }
        return false
    }

    /// Screen Time access was working and has been turned off in Settings. Every
    /// system lock Netlock applies lives behind that access, so this is the one
    /// state where nothing can be enforced at all.
    var isScreenTimeRevoked: Bool {
        accessRevoked
    }

    /// Setup is finished when every required layer is on. App locks are
    /// optional, so a phone without them is still finished — the score can
    /// never reach 100 without them, which is not the same thing. The Screen
    /// Time passcode counts as required: it is what keeps the layers on.
    var setupIncomplete: Bool {
        safariEnabled != true
            || !isAuthorized
            || !adultFilterOn
            || !(dnsInstalled && dnsEnabled)
            || !pinSet
            || !screenTimePasscodeConfirmed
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
        // A pause is deliberate: the parent gave the VPN slot away, so there is
        // nothing to lock. Only the PIN can pause, and turning filtering back on
        // needs no PIN.
        guard !filterPaused else { return false }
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

    /// 0–100, weighted by how much each layer actually covers. The filter VPN
    /// carries more weight now that it is the only thing standing between an app
    /// and its own resolver.
    var score: Int {
        var value = 0
        if isAuthorized && adultFilterOn { value += 30 }
        if dnsEnabled { value += 30 }
        if safariEnabled == true { value += 20 }
        if appsShielded { value += 10 }
        if browsersCovered { value += 10 }
        return value
    }

    var activeLayers: Int {
        var count = 0
        if isAuthorized && adultFilterOn { count += 1 }
        if dnsEnabled { count += 1 }
        if safariEnabled == true { count += 1 }
        if appsShielded { count += 1 }
        if browsersCovered { count += 1 }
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
    /// Other browsers use WebKit, so the system adult filter and the DNS filter
    /// reach their pages without locking the app. Safari gets the same two
    /// layers plus its own content blocker.
    var browsersFiltered: Bool {
        isAuthorized && adultFilterOn && dnsEnabled
    }

    /// A browser found on the phone is covered when it is shielded or when its
    /// content is filtered. Filtering is the default; blocking is optional.
    var browsersCovered: Bool { browsersShielded || browsersFiltered }

    /// Detected browsers that are not shielded. They do not have to be blocked:
    /// `browsersFiltered` covers their pages, so this is a list, not a checklist.
    var unblockedBrowsers: [DetectedApp] {
        detectedBrowsers.filter { !isBlocked($0) }
    }

    func isBlocked(_ app: DetectedApp) -> Bool {
        guard browsersShielded else { return false }
        return blockedBrowserIDs.contains(app.bundleID) || isSelected(app, in: browserSelection)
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
        confirmAccess()
        adultFilterOn = shields.isAdultFilterOn
        appsShielded = shields.areAppsShielded
        browsersShielded = shields.areBrowsersShielded
        detectedBrowsers = await AppDetector.installed()
        appRemovalBlocked = shields.isAppRemovalBlocked
        appInstallsBlocked = shields.isAppInstallsBlocked
        pinSet = PINStore.shared.isSet
        userKeywords = NetlockShared.userKeywords
        enforceAppRemovalBlocked()
        enforceAppInstallsBlocked()
        await refreshDNS()
        // Netlock's tunnel *is* the DNS layer, so a tunnel only counts as a
        // bypass when it isn't the one Netlock is running.
        vpnConnected = !filterPaused && VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
        safariEnabled = await SafariBlockerController.isEnabled()
        lastRefresh = .now

        trackAuthorization()
        await runCanaryIfDue()
        sharedEvents = NetlockShared.events()
        hasLoaded = true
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
        vpnConnected = !filterPaused
            && VPNMonitor.isConnected()
            && !snapshot.enabled
            && !snapshot.connecting

        if filterPaused || snapshot.enabled || !defaults.bool(forKey: Key.filterVPN) {
            tunnelDownSince = nil
        } else if !snapshot.connecting, tunnelDownSince == nil {
            tunnelDownSince = .now
        }

        // The on-demand rule is what brings the tunnel back after a reboot or a
        // network change. Nothing in the app can stop another VPN taking the
        // slot, so the rule is re-armed whenever it goes missing.
        if !filterPaused, snapshot.installed, !snapshot.onDemand, defaults.bool(forKey: Key.filterVPN) {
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

    /// A refusal is only acted on once a later read agrees with it. Without this
    /// the revoked screen and the "access is off" alert fired for a second or
    /// two on every cold start.
    private func confirmAccess() {
        guard authorizationStatus == .denied,
              defaults.bool(forKey: Key.hadAuthorization) else {
            accessRevoked = false
            return
        }
        guard accessCheck == nil else { return }

        accessCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled else { return }
            let status = AuthorizationCenter.shared.authorizationStatus
            self.accessCheck = nil
            self.authorizationStatus = status
            self.accessRevoked = status == .denied
            self.trackAuthorization()
        }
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
                self.confirmAccess()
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
            accessRevoked = false
        } else if authorizationStatus == .denied,
                  defaults.bool(forKey: Key.hadAuthorization),
                  accessRevoked {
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

    /// Records the parent's answer about the Screen Time passcode. Nothing on
    /// the phone can verify it, so the switch exists to stop setup claiming a
    /// protection that is not there.
    func setScreenTimePasscodeConfirmed(_ confirmed: Bool) {
        screenTimePasscodeConfirmed = confirmed
        defaults.set(confirmed, forKey: Key.screenTimePasscode)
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

    // MARK: - DNS

    /// Turns the filter VPN on. It is the DNS layer: every app's lookups go
    /// through Netlock's tunnel, and iOS allows no second VPN beside it.
    func installDNS() async {
        filterPaused = false
        defaults.set(false, forKey: Key.paused)
        NetlockShared.setPaused(false)
        isWorking = true
        do {
            try await tunnel.enable(
                dnsProvider,
                domains: blockedDomains,
                keywords: NetlockShared.allKeywords
            )
            defaults.set(true, forKey: Key.filterVPN)
        } catch {
            message = error.localizedDescription
        }
        isWorking = false
        await refreshDNS()
        vpnConnected = !filterPaused && VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
    }

    func removeDNS() async {
        defaults.set(false, forKey: Key.filterVPN)
        filterPaused = false
        defaults.set(false, forKey: Key.paused)
        NetlockShared.setPaused(false)
        tunnelDownSince = nil
        isWorking = true
        do {
            try await tunnel.remove()
        } catch {
            message = error.localizedDescription
        }
        isWorking = false
        await refreshDNS()
        vpnConnected = !filterPaused && VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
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

    /// Hands the one VPN slot to another app on purpose (Tailscale, say).
    ///
    /// The configuration stays installed, but the on-demand rule is cleared and
    /// the tunnel is stopped, so iOS can run the other VPN and Netlock stays out
    /// of the way. The dead-man switch comes off at the same time: a pause is a
    /// PIN decision, not a bypass. Turning filtering back on needs no PIN.
    func pauseFilter() async {
        isWorking = true
        // Set before the stop: the extension reads this in `stopTunnel`, and the
        // stop can land before this method resumes.
        NetlockShared.setPaused(true)
        do {
            try await tunnel.pause()
            filterPaused = true
            defaults.set(true, forKey: Key.paused)
            tunnelDownSince = nil
        } catch {
            NetlockShared.setPaused(false)
            message = error.localizedDescription
        }
        isWorking = false
        await refreshDNS()
        vpnConnected = false
        // A PIN-approved pause is the one case where the lock comes off without
        // the tunnel being back.
        shields.clearLockdown()
        NetlockShared.clearLockdownMark()
        lockdownOn = shields.isLockdownOn
    }

    /// Puts the filter back and clears the pause. The parent PIN is not needed:
    /// turning protection on never is.
    func resumeFilter() async {
        await installDNS()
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

    /// The canary is the only layer that checks the result instead of the
    /// switch: it looks up hosts only Netlock's own blocklist refuses. If they
    /// resolve, filtering is not happening whatever `NEVPNStatus` says.
    private func runCanaryIfDue() async {
        guard defaults.bool(forKey: Key.filterVPN), !filterPaused else {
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
            && !filterPaused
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

    // MARK: - Keywords

    /// The built-in keywords are always on. A parent can only add more.
    func addKeyword(_ raw: String) {
        guard let word = NetlockShared.normaliseKeyword(raw) else {
            message = "Use one word with 3 to 30 letters or numbers."
            return
        }
        guard !NetlockShared.defaultKeywords.contains(word), !userKeywords.contains(word) else {
            message = "That keyword is already on the list."
            return
        }
        guard userKeywords.count < NetlockShared.maxKeywords else {
            message = "You can add up to \(NetlockShared.maxKeywords) keywords."
            return
        }
        userKeywords.append(word)
        NetlockShared.userKeywords = userKeywords
        keywordsChanged()
    }

    func removeKeyword(_ word: String) {
        userKeywords.removeAll { $0 == word }
        NetlockShared.userKeywords = userKeywords
        keywordsChanged()
    }

    /// A new keyword has to reach three places: the tunnel's own filter, the
    /// Safari blocker, and the App Group copy the extensions read.
    private func keywordsChanged() {
        if dnsInstalled {
            let words = NetlockShared.allKeywords
            Task { try? await tunnel.updateKeywords(words) }
        }
        Task {
            try? await SafariBlockerController.reload()
            safariEnabled = await SafariBlockerController.isEnabled()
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
