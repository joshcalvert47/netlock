import FamilyControls
import Foundation
import ManagedSettings
import NetworkExtension
import Observation
import WidgetKit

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
        static let authorizedMember = "screenTimeAuthorizedMember"
        static let filterVPN = "filterVPNWanted"
        static let tamperLog = "tamperLog"
        static let denyRemoval = "denyAppRemovalWanted"
        static let denyInstalls = "denyAppInstallsWanted"
        static let paused = "filterVPNPaused"
        static let screenTimePasscode = "screenTimePasscodeConfirmed"
        static let allowOtherVPN = "allowOtherVPN"
        static let otherVPNBorrow = "otherVPNBorrowUntil"
        static let parentOnlySettings = "parentOnlySettings"
        static let parentBlockedApps = "parentBlockedAppBundleIDs"
        static let dismissedParentBlockedApps = "dismissedParentBlockedAppBundleIDs"
        static let parentAppLimits = "parentAppLimits"
        static let parentAppLimitRuleIDs = "parentAppLimitRuleIDs"
        static let parentScheduleApps = "parentScheduleApps"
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
    /// State of the skin filter Safari web extension, read from Safari.
    var skinExtensionEnabled: Bool?
    /// True when Safari reports either Netlock extension as off.
    var safariExtensionsOff: Bool {
        safariEnabled == false || skinExtensionEnabled == false
    }
    var adultFilterOn = false
    /// Blocks betting and casino sites through the filter VPN and Safari.
    var gamblingFilterOn = NetlockShared.gamblingFilterOn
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
    /// DNS protection is on when the filter VPN is running. The filter VPN is
    /// the DNS layer: every app's lookup goes through its tunnel.
    var dnsProtected: Bool { dnsEnabled }
    /// Phone, FaceTime and Messages stay usable while protection is down.
    var keepEssentialsOn = NetlockShared.essentialsOn
    /// Covers images with a skin-toned area in Safari (web extension).
    var skinFilterOn = NetlockShared.skinFilterOn
    var appRemovalBlocked = false
    var appInstallsBlocked = false
    var detectedBrowsers: [DetectedApp] = []
    var blockedBrowserIDs: Set<String>
    var appSelection: FamilyActivitySelection
    var browserSelection: FamilyActivitySelection
    /// Bundle ids a parent chose to block on this phone. The tokens are made
    /// here, because Screen Time tokens cannot be sent from another device.
    var parentBlockedApps: [String] = []
    /// Parent-chosen apps that were unlocked on this phone with the parent PIN.
    /// They stay off until the parent changes the blocked app list.
    var dismissedParentBlockedApps: [String] = []
    /// Per-app limits chosen by a parent, as app ids and minutes.
    var parentAppLimits: [AppLimit] = []
    /// Apps in the parent's schedule window, as app ids.
    var parentScheduleApps: [String] = []
    /// True when the filter VPN is wanted or running.
    var filterVpnOn: Bool { defaults.bool(forKey: Key.filterVPN) || dnsEnabled }
    var blockedDomains: [String]
    /// Sites a parent allowed, each with an optional end time. An allowed site
    /// wins over the blocklist and the keyword list.
    var allowedSites: [AllowedSite] = []
    /// Link to a parent phone. The child phone keeps its own credentials and
    /// pulls settings from the family server.
    let family = FamilyLinkController.shared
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
    /// Another VPN is running. It may keep the VPN slot until this time (one
    /// hour after it took over); after that Netlock reconnects its own tunnel.
    var otherVPNUntil: Date?
    /// True when a parent phone locked settings on this phone. All settings
    /// are greyed out and only the parent phone can change them.
    var parentOnlySettings = false
    /// Off by default. When on, another VPN can run for one hour before Netlock
    /// reconnects. When off, Netlock reconnects right away.
    var allowOtherVPN: Bool
    /// When the borrowed hour ends. The shield is off until then, and Netlock
    /// turns its own filter back on at that moment.
    var otherVPNBorrowUntil: Date?
    /// True while another VPN holds the one VPN slot: either the parent allowed
    /// it, or someone borrowed it for an hour on this phone.
    var otherVPNAllowed: Bool {
        if let until = otherVPNBorrowUntil, until > .now { return true }
        guard allowOtherVPN, let otherVPNUntil else { return false }
        return otherVPNUntil > .now
    }

    /// Blocked and total lookups per day for the last seven days.
    var weekly: [NetlockShared.DailyStat] = NetlockShared.weeklyStats()
    /// The child's own week report: daily limit days and focus sessions.
    var weekActivity: [NetlockShared.DayPlan] = NetlockShared.weekActivity()

    /// Days in a row, ending today, where a daily limit was set and not reached.
    var weekGoalStreak: Int {
        var streak = 0
        let days = weekActivity
        for (index, day) in days.enumerated().reversed() {
            // Today only counts once a limit or a hit is recorded for it.
            if index == days.count - 1, day.limitMinutes == 0, !day.limitHit { continue }
            if day.goalMet { streak += 1 } else { break }
        }
        return streak
    }

    /// Per-app daily limits and the schedule that blocks chosen apps.
    struct LimitRule: Identifiable {
        let id: UUID
        var minutes: Int
        var selection: FamilyActivitySelection

        var appCount: Int {
            selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
        }
    }

    var limitRules: [LimitRule] = []
    var limitScheduleOn = NetlockShared.scheduleOn
    var limitScheduleStart = NetlockShared.scheduleStart
    var limitScheduleEnd = NetlockShared.scheduleEnd
    var limitScheduleSelection = FamilyActivitySelection()
    var extraSchedules: [FamilyExtraSchedule] = NetlockShared.extraSchedules.map(FamilyExtraSchedule.init(shared:))

    /// Bedtime mode, the whole-device daily limit and the restriction pause.
    var bedtimeOn = NetlockShared.bedtimeOn
    var bedtimeStart = NetlockShared.bedtimeStart
    var bedtimeEnd = NetlockShared.bedtimeEnd
    var dailyLimitMinutes = NetlockShared.dailyLimitMinutes
    var restrictionsPausedUntil: Date? = NetlockShared.pauseUntil

    var restrictionsPaused: Bool {
        guard let until = restrictionsPausedUntil else { return false }
        return until > .now
    }

    /// Child-started homework focus mode. It shields other apps until this date.
    private(set) var focusUntil: Date? = NetlockShared.focusUntil

    var focusActive: Bool {
        guard let focusUntil else { return false }
        return focusUntil > .now
    }

    var focusSecondsLeft: Int {
        guard let focusUntil else { return 0 }
        return max(0, Int(focusUntil.timeIntervalSinceNow.rounded(.up)))
    }

    var message: String?
    /// True while settings from the parent phone are being applied, so those
    /// changes are not reported back to the parent as child changes.
    @ObservationIgnored private var isApplyingParentSettings = false

    /// Tells a linked parent phone that a setting changed on this phone. The
    /// parent phone shows a notification and keeps a short list of events.
    private func reportChildChange(_ detail: String) {
        guard !isApplyingParentSettings else { return }
        family.report(kind: "setting", detail: detail)
    }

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
    @ObservationIgnored private var otherVPNTimer: Task<Void, Never>?
    @ObservationIgnored private var lastAutoRestore: Date?
    @ObservationIgnored private var autoRestoreAttempts = 0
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
        allowedSites = NetlockShared.allowedSites.map {
            AllowedSite(domain: $0.domain, until: $0.until)
        }
        userKeywords = NetlockShared.userKeywords
        blockedBrowserIDs = Set(defaults.stringArray(forKey: Key.blockedBrowserIDs) ?? [])
        filterPaused = defaults.bool(forKey: Key.paused)
        let allowOther = defaults.bool(forKey: Key.allowOtherVPN)
        allowOtherVPN = allowOther
        if !allowOther { NetlockShared.clearOtherVPNWindow() }
        otherVPNUntil = NetlockShared.otherVPNUntil
        otherVPNBorrowUntil = defaults.object(forKey: Key.otherVPNBorrow) as? Date
        // "shieldSelection" is the key used before apps and browsers were split.
        appSelection = Self.decodeSelection(
            defaults.data(forKey: Key.apps) ?? defaults.data(forKey: "shieldSelection")
        )
        browserSelection = Self.decodeSelection(defaults.data(forKey: Key.browsers))
        parentOnlySettings = defaults.bool(forKey: Key.parentOnlySettings)
        parentBlockedApps = defaults.stringArray(forKey: Key.parentBlockedApps) ?? []
        dismissedParentBlockedApps = defaults.stringArray(forKey: Key.dismissedParentBlockedApps) ?? []
        if let data = defaults.data(forKey: Key.parentAppLimits),
           let saved = try? JSONDecoder().decode([AppLimit].self, from: data) {
            parentAppLimits = saved
        }
        parentScheduleApps = defaults.stringArray(forKey: Key.parentScheduleApps) ?? []
        screenTimePasscodeConfirmed = defaults.bool(forKey: Key.screenTimePasscode)
        tamperLog = (try? JSONDecoder().decode(
            [TamperEvent].self,
            from: defaults.data(forKey: Key.tamperLog) ?? Data()
        )) ?? []
        sharedEvents = NetlockShared.events()
        detectedBrowsers = AppDetector.probedInstalled()
        loadLimits()
    }

    private func reloadRestrictions() {
        bedtimeOn = NetlockShared.bedtimeOn
        bedtimeStart = NetlockShared.bedtimeStart
        bedtimeEnd = NetlockShared.bedtimeEnd
        dailyLimitMinutes = NetlockShared.dailyLimitMinutes
        restrictionsPausedUntil = NetlockShared.pauseUntil
        extraSchedules = NetlockShared.extraSchedules.map(FamilyExtraSchedule.init(shared:))
    }

    private func loadLimits() {
        limitRules = NetlockShared.limitRules.compactMap { rule in
            let selection = ScreenTimeLimits.decode(rule.selection)
            guard !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty else {
                return nil
            }
            return LimitRule(
                id: UUID(uuidString: rule.id) ?? UUID(),
                minutes: rule.minutes,
                selection: selection
            )
        }
        limitScheduleSelection = ScreenTimeLimits.decode(NetlockShared.scheduleSelection)
        extraSchedules = NetlockShared.extraSchedules.map(FamilyExtraSchedule.init(shared:))
    }

    private func saveLimits() {
        let data: [NetlockShared.LimitRuleData] = limitRules.compactMap { rule in
            guard let encoded = ScreenTimeLimits.encode(rule.selection) else { return nil }
            return NetlockShared.LimitRuleData(
                id: rule.id.uuidString,
                minutes: rule.minutes,
                selection: encoded
            )
        }
        NetlockShared.setLimitRules(data)
        NetlockShared.setScheduleWindow(start: limitScheduleStart, end: limitScheduleEnd)
        NetlockShared.setScheduleOn(limitScheduleOn)
        NetlockShared.setScheduleSelection(ScreenTimeLimits.encode(limitScheduleSelection))
        NetlockShared.setExtraSchedules(extraSchedules.map(\.shared))
        ScreenTimeLimits.apply()
    }

    // MARK: - Focus mode

    /// Starts a child-controlled focus session. Phone, FaceTime, Messages and
    /// Netlock stay usable through the separate focus shield store.
    func startFocus(minutes: Int = 30) {
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        focusUntil = end
        NetlockShared.setFocus(until: end)
        NetlockShared.beginFocus(minutes: minutes, now: .now)
        shields.applyFocus()
        message = "Focus mode on for \(minutes) minutes. Other apps are blocked until it ends."
    }

    func endFocus() {
        NetlockShared.finishFocus()
        focusUntil = nil
        NetlockShared.setFocus(until: nil)
        shields.clearFocus()
        weekActivity = NetlockShared.weekActivity()
        updateWidget()
        message = "Focus mode is off."
    }

    /// Clears an expired focus session and puts the shield back after launch.
    func refreshFocusState(now: Date = .now) {
        let shared = NetlockShared.focusUntil
        if let until = shared, until > now {
            focusUntil = until
            if !shields.isFocusShieldOn { shields.applyFocus() }
        } else if shared != nil || focusUntil != nil {
            if let until = shared { NetlockShared.finishFocus(now: until) }
            focusUntil = nil
            NetlockShared.setFocus(until: nil)
            shields.clearFocus()
            weekActivity = NetlockShared.weekActivity()
            updateWidget()
            message = "Focus mode ended. Your apps are open again."
        }
    }

    // MARK: - App limits and schedule

    func addLimitRule(selection: FamilyActivitySelection, minutes: Int) {
        guard !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty else {
            message = "Choose at least one app first."
            return
        }
        guard minutes >= 1 else { return }
        limitRules.append(
            LimitRule(id: UUID(), minutes: min(minutes, 24 * 60), selection: selection)
        )
        saveLimits()
    }

    func removeLimitRule(id: UUID) {
        limitRules.removeAll { $0.id == id }
        saveLimits()
    }

    func updateLimitRule(id: UUID, minutes: Int) {
        guard let index = limitRules.firstIndex(where: { $0.id == id }), minutes >= 1 else { return }
        limitRules[index].minutes = min(minutes, 24 * 60)
        saveLimits()
    }

    func setLimitSchedule(on: Bool) {
        limitScheduleOn = on
        saveLimits()
    }

    func setLimitSchedule(start: Int, end: Int) {
        limitScheduleStart = min(max(start, 0), 1439)
        limitScheduleEnd = min(max(end, 0), 1439)
        saveLimits()
    }

    func setLimitScheduleSelection(_ selection: FamilyActivitySelection) {
        limitScheduleSelection = selection
        saveLimits()
    }

    func setBedtime(on: Bool) {
        let changed = bedtimeOn != on
        bedtimeOn = on
        saveRestrictions()
        if changed {
            reportChildChange(on ? "Quiet hours were turned on on the child phone." : "Quiet hours were turned off on the child phone.")
        }
    }

    func setBedtimeWindow(start: Int, end: Int) {
        let nextStart = min(max(start, 0), 1439)
        let nextEnd = min(max(end, 0), 1439)
        let changed = nextStart != bedtimeStart || nextEnd != bedtimeEnd
        bedtimeStart = nextStart
        bedtimeEnd = nextEnd
        saveRestrictions()
        if changed {
            reportChildChange("Quiet hours were changed on the child phone.")
        }
    }

    /// Pass nil to turn the whole-device daily limit off.
    func setDailyLimit(minutes: Int?) {
        let next: Int
        if let minutes {
            next = min(max(minutes, 15), 12 * 60)
        } else {
            next = 0
        }
        let changed = next != dailyLimitMinutes
        dailyLimitMinutes = next
        saveRestrictions()
        if changed {
            reportChildChange(next > 0 ? "The daily time limit was changed on the child phone." : "The daily time limit was turned off on the child phone.")
        }
    }

    private func saveRestrictions() {
        NetlockShared.setBedtimeOn(bedtimeOn)
        NetlockShared.setBedtimeWindow(start: bedtimeStart, end: bedtimeEnd)
        NetlockShared.setDailyLimitMinutes(dailyLimitMinutes)
        ScreenTimeLimits.apply()
        updateWidget()
    }

    /// Pauses the Screen Time restrictions for `duration` seconds, or until the
    /// parent resumes when nil. The pause is stored in the App Group and a
    /// DeviceActivity interval ends it while the app is closed.
    func pauseRestrictions(for duration: TimeInterval?) {
        let until: Date
        if let duration {
            until = Date().addingTimeInterval(duration)
        } else {
            until = Date().addingTimeInterval(10 * 365 * 86_400)
        }
        NetlockShared.setPause(until: until)
        restrictionsPausedUntil = until
        NetlockShared.log(
            "limits",
            duration == nil
                ? "Restrictions paused until resumed"
                : "Restrictions paused for \(Int(duration! / 60)) min"
        )
        ScreenTimeLimits.apply()
        updateWidget()
        reportChildChange(duration == nil
            ? "Restrictions were paused until resumed on the child phone."
            : "Restrictions were paused for \(Int(duration! / 60)) min on the child phone.")
    }

    func resumeRestrictions() {
        NetlockShared.setPause(until: nil)
        restrictionsPausedUntil = nil
        NetlockShared.log("limits", "Restrictions resumed")
        ScreenTimeLimits.apply()
        updateWidget()
        reportChildChange("Restrictions were resumed on the child phone.")
    }

    /// Clears in-memory protection state after a local factory reset. Storage
    /// is wiped by `LocalReset` before this runs.
    func resetLocalState() {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        dnsInstalled = false
        dnsEnabled = false
        tunnelConnecting = false
        safariEnabled = nil
        skinExtensionEnabled = nil
        adultFilterOn = false
        gamblingFilterOn = NetlockShared.gamblingFilterOn
        appsShielded = false
        browsersShielded = false
        vpnConnected = false
        lockdownOn = false
        tamperLog = []
        sharedEvents = NetlockShared.events()
        canaryResult = nil
        lastCanaryCheck = nil
        keepEssentialsOn = NetlockShared.essentialsOn
        skinFilterOn = NetlockShared.skinFilterOn
        appRemovalBlocked = false
        appInstallsBlocked = false
        detectedBrowsers = []
        blockedBrowserIDs = []
        appSelection = FamilyActivitySelection()
        browserSelection = FamilyActivitySelection()
        parentBlockedApps = []
        dismissedParentBlockedApps = []
        parentAppLimits = []
        defaults.removeObject(forKey: Key.parentAppLimitRuleIDs)
        parentScheduleApps = []
        blockedDomains = []
        allowedSites = NetlockShared.allowedSites.map { AllowedSite(domain: $0.domain, until: $0.until) }
        userKeywords = NetlockShared.userKeywords
        pinSet = false
        screenTimePasscodeConfirmed = false
        filterPaused = false
        otherVPNUntil = nil
        otherVPNBorrowUntil = nil
        parentOnlySettings = false
        allowOtherVPN = NetlockShared.allowOtherVPN
        weekly = NetlockShared.weeklyStats()
        limitRules = []
        limitScheduleOn = NetlockShared.scheduleOn
        limitScheduleStart = NetlockShared.scheduleStart
        limitScheduleEnd = NetlockShared.scheduleEnd
        limitScheduleSelection = FamilyActivitySelection()
        extraSchedules = NetlockShared.extraSchedules.map(FamilyExtraSchedule.init(shared:))
        focusUntil = nil
        NetlockShared.setFocus(until: nil)
        shields.clearFocus()
        bedtimeOn = NetlockShared.bedtimeOn
        bedtimeStart = NetlockShared.bedtimeStart
        bedtimeEnd = NetlockShared.bedtimeEnd
        dailyLimitMinutes = NetlockShared.dailyLimitMinutes
        restrictionsPausedUntil = NetlockShared.pauseUntil
        isWorking = false
        isRefreshing = false
        message = nil
    }

    // MARK: - Derived state

    /// iOS 26.4 answers `.approvedWithDataAccess` when the parent also allows
    /// app and usage data. That is a wider grant, not a narrower one, so both
    /// approved states count as access.
    var isAuthorized: Bool {
        authorizationStatus == .approved || authorizationStatus == .approvedWithDataAccess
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
    /// Time passcode counts as required: it is what keeps the layers on. DNS
    /// filtering counts through the filter VPN.
    var setupIncomplete: Bool {
        safariEnabled != true
            || skinExtensionEnabled == false
            || !isAuthorized
            || !adultFilterOn
            || !dnsProtected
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
        guard defaults.bool(forKey: "didCompleteOnboarding") else { return false }
        guard defaults.bool(forKey: Key.filterVPN) else { return false }
        // Another VPN is allowed to run for up to an hour. Do not lock while
        // it holds the slot; Netlock reconnects when the hour is over.
        if vpnConnected || otherVPNAllowed { return false }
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
        if dnsProtected { value += 30 }
        if safariEnabled == true { value += 20 }
        if appsShielded { value += 10 }
        if browsersCovered { value += 10 }
        return value
    }

    var activeLayers: Int {
        var count = 0
        if isAuthorized && adultFilterOn { count += 1 }
        if dnsProtected { count += 1 }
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
        var count = appSelection.applicationTokens.count + appSelection.categoryTokens.count
        for id in parentBlockedApps {
            if let token = AppDetector.token(forBundleID: id),
               appSelection.applicationTokens.contains(token) { continue }
            count += 1
        }
        return count
    }
    var blockedBrowsersCount: Int {
        browserSelection.applicationTokens.count + browserSelection.categoryTokens.count
    }
    /// Other browsers use WebKit, so the system adult filter and the DNS filter
    /// reach their pages without locking the app. Safari gets the same two
    /// layers plus its own content blocker.
    var browsersFiltered: Bool {
        isAuthorized && adultFilterOn && dnsProtected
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
        gamblingFilterOn = NetlockShared.gamblingFilterOn
        if isAuthorized, !parentBlockedApps.isEmpty {
            await AppDetector.refreshTokenCache()
            shields.applyApps(appSelection, bundleIDs: Set(parentBlockedApps))
        }
        appsShielded = shields.areAppsShielded
        browsersShielded = shields.areBrowsersShielded
        detectedBrowsers = await AppDetector.installed()
        appRemovalBlocked = shields.isAppRemovalBlocked
        appInstallsBlocked = shields.isAppInstallsBlocked
        pinSet = PINStore.shared.isSet
        userKeywords = NetlockShared.userKeywords
        skinFilterOn = NetlockShared.skinFilterOn
        enforceAppRemovalBlocked()
        enforceAppInstallsBlocked()
        await refreshDNS()
        // Netlock's tunnel *is* the DNS layer, so a tunnel only counts as a
        // bypass when it isn't the one Netlock is running.
        vpnConnected = !filterPaused && VPNMonitor.isConnected() && !dnsEnabled && !tunnelConnecting
        safariEnabled = await SafariBlockerController.isEnabled()
        skinExtensionEnabled = await SafariBlockerController.isExtensionEnabled(
            identifier: SafariBlockerController.skinIdentifier
        )
        lastRefresh = .now

        trackAuthorization()
        await runCanaryIfDue()
        sharedEvents = NetlockShared.events()
        weekly = NetlockShared.weeklyStats()
        reloadRestrictions()
        refreshFocusState()
        ScreenTimeLimits.apply()
        updateWidget()
        hasLoaded = true
        Notifier.requestAuthorization()
        startTunnelWatchdog()
        startTunnelHeartbeat()
        resumeFilterVPNIfNeeded()
        pruneExpiredAllowedSites()
        await family.tick(model: self)
    }

    /// Writes the current state to the App Group for the home screen widget
    /// and asks WidgetKit to redraw it.
    func updateWidget() {
        NetlockShared.finishFocusIfDue()
        NetlockShared.recordDailyLimit(minutes: dailyLimitMinutes)
        weekActivity = NetlockShared.weekActivity()
        let status: String
        if filterPaused {
            status = "Paused"
        } else if accessRevoked {
            status = "Access off"
        } else if isProtectionDown {
            status = "Protection off"
        } else if dnsProtected {
            status = "Protected"
        } else if defaults.bool(forKey: Key.filterVPN) {
            status = "Connecting"
        } else {
            status = "Off"
        }
        NetlockShared.setWidgetState(status: status, blockedToday: NetlockShared.blockedToday)
        WidgetCenter.shared.reloadAllTimelines()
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

        let wanted = defaults.bool(forKey: Key.filterVPN)
        let now = Date.now
        if filterPaused || !wanted {
            tunnelDownSince = nil
            if filterPaused { NetlockShared.clearOtherVPNWindow() }
        } else if snapshot.enabled {
            tunnelDownSince = nil
            NetlockShared.clearOtherVPNWindow()
        } else if snapshot.connecting {
            // The tunnel is coming back; leave the hour alone.
        } else if allowOtherVPN, vpnConnected || NetlockShared.otherVPNUntil != nil {
            // Another VPN took the slot (or the tunnel stopped on its own).
            // With Allow other VPNs on, give it one hour, then reconnect.
            let until = NetlockShared.beginOtherVPNWindow()
            if until > now {
                await tunnel.suspendOnDemand()
            } else if snapshot.installed {
                await tunnel.rearmOnDemand()
            }
        } else if tunnelDownSince == nil {
            tunnelDownSince = .now
        }
        otherVPNUntil = NetlockShared.otherVPNUntil
        expireOtherVPNBorrowIfNeeded()
        restoreFilterVPNIfMissing()
        updateWidget()

        // The on-demand rule is what brings the tunnel back after a reboot or a
        // network change. While another VPN holds the slot it stays off.
        if !filterPaused, snapshot.installed, wanted,
           !otherVPNAllowed, !snapshot.onDemand {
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
                let reason = "The filter VPN was not connected."
                NetlockShared.markLockdownArmed(reason: reason)
            }
        } else if dnsProtected, shields.isLockdownOn {
            // Only a connected filter tunnel lifts the lock. Anything else —
            // a reconnect, a launch that has not read the tunnel yet, a revoked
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
        defaults.set(member.rawValue, forKey: Key.authorizedMember)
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
            // A parent can only pick blocked apps from the list this phone
            // sends, so sync again now that access may have changed.
            await family.tick(model: self, force: true)
        }
    }

    /// True when iOS lets Netlock read the list of installed apps.
    var hasAppListAccess: Bool {
        if #available(iOS 26.4, *) {
            return authorizationStatus == .approvedWithDataAccess
        }
        return false
    }

    /// True when Screen Time is on but app and usage data is not allowed yet.
    /// Asking again shows the data-access prompt on iOS 26.4 and later.
    var canAskForAppListAccess: Bool {
        if #available(iOS 26.4, *) {
            return authorizationStatus == .approved
        }
        return false
    }

    /// Asks iOS for Screen Time access again, so the person can allow app and
    /// usage data. Without it the child phone can only share browsers.
    func requestAppListAccess() async {
        let raw = defaults.object(forKey: Key.authorizedMember) as? Int
            ?? FamilyControlsMember.child.rawValue
        let member = FamilyControlsMember(rawValue: raw) ?? .child
        await authorize(as: member)
    }

    func setAdultFilter(_ enabled: Bool) async {
        let was = adultFilterOn
        await perform {
            if enabled {
                guard self.isAuthorized else { throw LayerError.notAuthorized }
                self.shields.applyAdultFilter(blocked: self.blockedDomains, allowed: self.activeAllowedDomains)
            } else {
                self.shields.clearAdultFilter()
            }
        }
        adultFilterOn = shields.isAdultFilterOn
        if adultFilterOn != was {
            reportChildChange(enabled ? "The adult filter was turned on on the child phone." : "The adult filter was turned off on the child phone.")
        }
    }

    /// Turns the gambling block on or off. The filter VPN reads the App Group
    /// flag live; Safari needs a rule reload to add or drop the list.
    func setGamblingFilter(_ enabled: Bool) async {
        let was = gamblingFilterOn
        NetlockShared.setGamblingFilterOn(enabled)
        gamblingFilterOn = enabled
        if gamblingFilterOn != was {
            try? await SafariBlockerController.reload()
            reportChildChange(enabled ? "The gambling filter was turned on on the child phone." : "The gambling filter was turned off on the child phone.")
        }
    }

    func setAppsLocked(_ enabled: Bool) async {
        let hasSelection = !appSelection.applicationTokens.isEmpty
            || !appSelection.categoryTokens.isEmpty
            || !parentBlockedApps.isEmpty
        guard !enabled || hasSelection else {
            message = "Choose at least one app first."
            return
        }
        let was = appsShielded
        if enabled, !parentBlockedApps.isEmpty {
            await AppDetector.refreshTokenCache()
        }
        await perform {
            if enabled {
                guard self.isAuthorized else { throw LayerError.notAuthorized }
                self.shields.applyApps(
                    self.appSelection,
                    bundleIDs: Set(self.parentBlockedApps)
                )
            } else {
                // A parent PIN unlocks every app, including parent-chosen apps.
                // The parent list comes back only when the parent changes it.
                self.shields.clearApps()
            }
        }
        if !enabled {
            if !parentBlockedApps.isEmpty {
                dismissedParentBlockedApps = parentBlockedApps
                defaults.set(dismissedParentBlockedApps, forKey: Key.dismissedParentBlockedApps)
                parentBlockedApps = []
                defaults.removeObject(forKey: Key.parentBlockedApps)
            }
        } else if !dismissedParentBlockedApps.isEmpty {
            dismissedParentBlockedApps = []
            defaults.removeObject(forKey: Key.dismissedParentBlockedApps)
        }
        appsShielded = shields.areAppsShielded
        if appsShielded != was {
            reportChildChange(enabled ? "Locked apps were changed on the child phone." : "Locked apps were unlocked on the child phone.")
        }
    }

    func setBrowsersLocked(_ enabled: Bool) async {
        let hasSelection = !browserSelection.applicationTokens.isEmpty
            || !browserSelection.categoryTokens.isEmpty
        guard !enabled || hasSelection || !blockedBrowserIDs.isEmpty else {
            message = "Choose the browsers to block first."
            return
        }
        let was = browsersShielded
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
        if browsersShielded != was {
            reportChildChange(enabled ? "Blocked browsers were changed on the child phone." : "Blocked browsers were unlocked on the child phone.")
        }
    }

    func saveAppSelection(_ selection: FamilyActivitySelection) {
        // Apps the child removed from a parent-chosen list stay off until the
        // parent changes the list.
        var removed: [String] = []
        for id in parentBlockedApps {
            if let token = AppDetector.token(forBundleID: id),
               !selection.applicationTokens.contains(token) {
                removed.append(id)
            }
        }
        if !removed.isEmpty {
            parentBlockedApps.removeAll { removed.contains($0) }
            dismissedParentBlockedApps = Array(Set(dismissedParentBlockedApps).union(removed))
            defaults.set(parentBlockedApps, forKey: Key.parentBlockedApps)
            defaults.set(dismissedParentBlockedApps, forKey: Key.dismissedParentBlockedApps)
        }
        appSelection = selection
        defaults.set(try? PropertyListEncoder().encode(selection), forKey: Key.apps)
        if appsShielded || !parentBlockedApps.isEmpty {
            shields.applyApps(selection, bundleIDs: Set(parentBlockedApps))
            appsShielded = shields.areAppsShielded
        }
    }

    /// The lock-apps picker selection. Parent-chosen apps are added as tokens
    /// so they show as selected on this phone.
    var appsPickerSelection: FamilyActivitySelection {
        var selection = appSelection
        let ids = Set(parentBlockedApps).union(dismissedParentBlockedApps)
        if !ids.isEmpty {
            for id in ids {
                if let token = AppDetector.token(forBundleID: id) {
                    selection.applicationTokens.insert(token)
                }
            }
        }
        return selection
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
        let was = appRemovalBlocked
        await perform {
            guard self.isAuthorized else { throw LayerError.notAuthorized }
            self.shields.setAppRemovalBlocked(blocked)
        }
        defaults.set(blocked, forKey: Key.denyRemoval)
        appRemovalBlocked = shields.isAppRemovalBlocked
        if appRemovalBlocked != was {
            reportChildChange(blocked ? "Netlock deletion protection was turned on on the child phone." : "Netlock deletion protection was turned off on the child phone.")
        }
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
        let was = appInstallsBlocked
        await perform {
            guard self.isAuthorized else { throw LayerError.notAuthorized }
            self.shields.setAppInstallsBlocked(blocked)
        }
        defaults.set(blocked, forKey: Key.denyInstalls)
        appInstallsBlocked = shields.isAppInstallsBlocked
        if appInstallsBlocked != was {
            reportChildChange(blocked ? "New app installs were blocked on the child phone." : "New app installs were allowed on the child phone.")
        }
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
        // Turning the shield on by hand also ends a borrowed hour.
        otherVPNTimer?.cancel()
        otherVPNTimer = nil
        otherVPNBorrowUntil = nil
        defaults.removeObject(forKey: Key.otherVPNBorrow)
        autoRestoreAttempts = 0
        defaults.set(false, forKey: Key.paused)
        NetlockShared.setPaused(false)
        NetlockShared.clearOtherVPNWindow()
        otherVPNUntil = nil
        recoveryAttempt = 0
        warnedTunnelTakeover = false
        isWorking = true
        do {
            try await tunnel.enable(
                dnsProvider,
                domains: blockedDomains,
                allowedSites: tunnelAllowedSites,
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
        otherVPNUntil = nil
        otherVPNBorrowUntil = nil
        otherVPNTimer?.cancel()
        otherVPNTimer = nil
        defaults.removeObject(forKey: Key.otherVPNBorrow)
        NetlockShared.clearOtherVPNWindow()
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
        reportChildChange("The filter VPN was paused on the child phone.")
        isWorking = true
        // Set before the stop: the extension reads this in `stopTunnel`, and the
        // stop can land before this method resumes.
        NetlockShared.setPaused(true)
        NetlockShared.clearOtherVPNWindow()
        otherVPNUntil = nil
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
        reportChildChange("The filter VPN was resumed on the child phone.")
        await installDNS()
    }

    // MARK: - Borrowed VPN hour

    /// Hands the one VPN slot to another app for a set number of hours, with
    /// the parent PIN. The shield turns itself back on when the time is over,
    /// so a borrowed slot never becomes a permanent hole.
    func borrowVPNForOtherApp(hours: Int = 1) async {
        let until = Date().addingTimeInterval(TimeInterval(max(1, hours) * 3600))
        otherVPNBorrowUntil = until
        defaults.set(until, forKey: Key.otherVPNBorrow)
        reportChildChange("The shield was turned off for \(hours) hour(s) on the child phone to allow another VPN.")
        recordTamper("The shield was turned off for \(hours) hour(s) to allow another VPN.")
        isWorking = true
        // Set before the stop: the extension reads this in `stopTunnel`, and the
        // stop can land before this method resumes.
        NetlockShared.setPaused(true)
        NetlockShared.clearOtherVPNWindow()
        otherVPNUntil = nil
        do {
            try await tunnel.pause()
            filterPaused = true
            defaults.set(true, forKey: Key.paused)
            tunnelDownSince = nil
        } catch {
            // The tunnel never stopped, so there is no borrowed hour to keep.
            message = error.localizedDescription
            otherVPNBorrowUntil = nil
            defaults.removeObject(forKey: Key.otherVPNBorrow)
            NetlockShared.setPaused(false)
            otherVPNTimer?.cancel()
            otherVPNTimer = nil
        }
        isWorking = false
        // A borrowed slot is a PIN decision, so the dead-man switch comes off
        // with it and comes back when the shield does.
        shields.clearLockdown()
        NetlockShared.clearLockdownMark()
        lockdownOn = shields.isLockdownOn
        startOtherVPNTimer()
        // Best effort while the app is closed: iOS decides when this runs, but
        // it is the only code that can put the shield back without the app open.
        BackgroundRefresh.schedule(at: until)
        await refreshDNS()
    }

    /// Ends a borrowed hour early and puts the shield back on.
    func endOtherVPNBorrow() async {
        await closeOtherVPNBorrow(automatic: false)
    }

    private func closeOtherVPNBorrow(automatic: Bool) async {
        otherVPNTimer?.cancel()
        otherVPNTimer = nil
        otherVPNBorrowUntil = nil
        defaults.removeObject(forKey: Key.otherVPNBorrow)
        NetlockShared.clearOtherVPNWindow()
        NetlockShared.setPaused(false)
        otherVPNUntil = nil
        filterPaused = false
        defaults.set(false, forKey: Key.paused)
        if automatic {
            NetlockShared.log("shield", "The borrowed hour ended. The shield turned back on.")
            Notifier.post(
                title: "Netlock is back on",
                body: "The hour for the other VPN is over, so the shield is on again."
            )
        }
        await installDNS()
    }

    /// Wakes up at the end of the borrowed hour while the app runs. A relaunch
    /// or a scene change catches it too, through `expireOtherVPNBorrowIfNeeded`.
    private func startOtherVPNTimer() {
        otherVPNTimer?.cancel()
        guard let until = otherVPNBorrowUntil else { return }
        otherVPNTimer = Task { [weak self] in
            let wait = until.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard let self, !Task.isCancelled else { return }
            await self.closeOtherVPNBorrow(automatic: true)
        }
    }

    /// Closes a borrowed hour that ran out while the app was asleep or closed.
    private func expireOtherVPNBorrowIfNeeded() {
        guard let until = otherVPNBorrowUntil else { return }
        guard until <= .now else {
            startOtherVPNTimer()
            return
        }
        otherVPNBorrowUntil = nil
        Task { await closeOtherVPNBorrow(automatic: true) }
    }

    /// The shield is meant to be on. If its configuration went away — removed in
    /// Settings, or dropped by iOS — put it back without waiting for anyone to
    /// notice. Netlock's own off switch sets the wanted flag first, so this
    /// never fights a deliberate stop.
    private func restoreFilterVPNIfMissing() {
        guard defaults.bool(forKey: "didCompleteOnboarding"),
              defaults.bool(forKey: Key.filterVPN),
              !filterPaused,
              !otherVPNAllowed,
              !isWorking,
              !dnsInstalled
        else { return }
        if let lastAutoRestore, Date.now.timeIntervalSince(lastAutoRestore) < 60 { return }
        guard autoRestoreAttempts < 3 else { return }
        autoRestoreAttempts += 1
        lastAutoRestore = .now
        if autoRestoreAttempts == 1 {
            recordTamper("The filter VPN was removed. Netlock is putting it back on.")
        }
        Task { await installDNS() }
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
                await self.family.tick(model: self)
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
        if allowOtherVPN {
            recordTamper("Another VPN replaced the filter VPN. Netlock reconnects in 1 hour.")
            NetlockShared.log("takeover", "Another VPN took the connection. Netlock reconnects in 1 hour.")
            Notifier.post(
                title: "Another VPN is on",
                body: "Netlock lets it run for 1 hour, then reconnects the filter."
            )
        } else {
            recordTamper("Another VPN replaced the filter VPN. Netlock is reconnecting.")
            NetlockShared.log("takeover", "Another VPN took the connection. Netlock is reconnecting.")
            Notifier.post(
                title: "Another VPN is on",
                body: "Netlock is reconnecting the filter."
            )
        }
    }

    /// Lets another VPN run for up to one hour before Netlock reconnects.
    /// Off by default. Turning it off drops any running hour and reconnects
    /// the filter at once.
    func setAllowOtherVPN(_ on: Bool) {
        let changed = allowOtherVPN != on
        allowOtherVPN = on
        defaults.set(on, forKey: Key.allowOtherVPN)
        NetlockShared.setAllowOtherVPN(on)
        if changed {
            reportChildChange(on ? "Other VPNs were allowed on the child phone." : "Other VPNs were blocked on the child phone.")
        }
        guard !on else { return }
        NetlockShared.clearOtherVPNWindow()
        otherVPNUntil = nil
        Task {
            await refreshDNS()
            recoverFilterVPN()
        }
    }

    /// The canary is the only layer that checks the result instead of the
    /// switch: it looks up hosts only Netlock's own blocklist refuses. If they
    /// resolve, filtering is not happening whatever `NEVPNStatus` says.
    private func runCanaryIfDue() async {
        let tunnelOn = defaults.bool(forKey: Key.filterVPN) && !filterPaused
        guard tunnelOn else {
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
                "Test sites resolved normally while filtering was on."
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
            && !otherVPNAllowed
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
                await self.tunnel.rearmOnDemand()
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
                NetlockShared.clearOtherVPNWindow()
                self.otherVPNUntil = nil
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
        reportChildChange("A blocked word was added on the child phone.")
    }

    func removeKeyword(_ word: String) {
        userKeywords.removeAll { $0 == word }
        NetlockShared.userKeywords = userKeywords
        keywordsChanged()
        reportChildChange("A blocked word was removed on the child phone.")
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

    func setSkinFilter(_ enabled: Bool) {
        let changed = skinFilterOn != enabled
        skinFilterOn = enabled
        NetlockShared.setSkinFilterOn(enabled)
        if changed {
            reportChildChange(enabled ? "The skin filter was turned on on the child phone." : "The skin filter was turned off on the child phone.")
        }
    }

    func reloadSafari() async {
        do {
            try await SafariBlockerController.reload()
        } catch {
            message = "Safari couldn't load the rules. Turn Netlock on under Safari Extensions first, then try again."
        }
        safariEnabled = await SafariBlockerController.isEnabled()
        skinExtensionEnabled = await SafariBlockerController.isExtensionEnabled(
            identifier: SafariBlockerController.skinIdentifier
        )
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
            shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
        }
        syncTunnelDomains()
        reportChildChange("A blocked site was added on the child phone.")
    }

    func removeBlockedDomain(_ domain: String) {
        blockedDomains.removeAll { $0 == domain }
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
        }
        syncTunnelDomains()
        reportChildChange("A blocked site was removed on the child phone.")
    }

    func removeBlockedDomains(at offsets: IndexSet) {
        blockedDomains = blockedDomains.enumerated()
            .filter { !offsets.contains($0.offset) }
            .map(\.element)
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
        }
        syncTunnelDomains()
        reportChildChange("Blocked sites were removed on the child phone.")
    }

    /// Extra sites live in the tunnel's configuration, so they are refused for
    /// every app and not just in Safari.
    private func syncTunnelDomains() {
        guard dnsInstalled else { return }
        let domains = blockedDomains
        Task { try? await tunnel.updateDomains(domains) }
    }

    // MARK: - Allowed sites (parent link)

    /// Allowed sites whose end time has not passed, as plain domain names for
    /// the Screen Time adult filter.
    private var activeAllowedDomains: [String] {
        let now = Date.now
        return allowedSites
            .filter { $0.until == nil || $0.until! > now }
            .map(\.domain)
    }

    private var tunnelAllowedSites: [FilterVPNController.AllowedSiteEntry] {
        let now = Date.now
        return allowedSites
            .filter { $0.until == nil || $0.until! > now }
            .map { FilterVPNController.AllowedSiteEntry(domain: $0.domain, until: $0.until) }
    }

    /// Replaces the blocked site list (used by a parent change).
    func setBlockedDomains(_ sites: [String]) {
        let cleaned = Self.normaliseDomains(sites)
        guard cleaned != blockedDomains else { return }
        blockedDomains = cleaned
        defaults.set(blockedDomains, forKey: Key.blockedDomains)
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
        }
        syncTunnelDomains()
    }

    /// Replaces the allowed site list (used by a parent change).
    func setAllowedSites(_ sites: [AllowedSite]) {
        let cleaned = Self.normaliseAllowedSites(sites)
        guard cleaned != allowedSites else { return }
        allowedSites = cleaned
        NetlockShared.setAllowedSites(cleaned.map {
            NetlockShared.AllowedSiteData(domain: $0.domain, until: $0.until)
        })
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
        }
        if dnsInstalled {
            let entries = tunnelAllowedSites
            Task { try? await tunnel.updateAllowedSites(entries) }
        }
    }

    /// Adds a site the child may open. When `hours` is set, the entry wins only
    /// for that long and then falls back to the normal rules.
    func addAllowedSite(_ raw: String, hours: Int? = nil) {
        guard let domain = Self.normaliseDomain(raw) else {
            message = "Enter a site like example.com."
            return
        }
        guard allowedSites.count < 50 else {
            message = "You can allow up to 50 sites."
            return
        }
        let until = hours.map { Date.now.addingTimeInterval(TimeInterval($0 * 3600)) }
        var next = allowedSites.filter { $0.domain != domain }
        next.append(AllowedSite(domain: domain, until: until))
        setAllowedSites(next)
        reportChildChange("An allowed site was added on the child phone.")
    }

    func removeAllowedSite(_ domain: String) {
        guard allowedSites.contains(where: { $0.domain == domain }) else { return }
        setAllowedSites(allowedSites.filter { $0.domain != domain })
        reportChildChange("An allowed site was removed on the child phone.")
    }

    /// Drops allowed sites whose end time has passed, so the list on screen and
    /// the tunnel configuration stay small.
    private func pruneExpiredAllowedSites() {
        let now = Date.now
        let active = allowedSites.filter { $0.until == nil || $0.until! > now }
        guard active.count != allowedSites.count else { return }
        allowedSites = active
        NetlockShared.setAllowedSites(active.map {
            NetlockShared.AllowedSiteData(domain: $0.domain, until: $0.until)
        })
        if adultFilterOn {
            shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
        }
        if dnsInstalled {
            let entries = tunnelAllowedSites
            Task { try? await tunnel.updateAllowedSites(entries) }
        }
    }

    static func normaliseDomain(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }
        if name.hasSuffix(".") { name.removeLast() }
        guard name.contains("."), !name.contains(" "), name.count <= 253 else { return nil }
        guard name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }),
              !name.contains("..")
        else { return nil }
        return name
    }

    private static func normaliseDomains(_ raw: [String]) -> [String] {
        var out: [String] = []
        for item in raw {
            guard let domain = normaliseDomain(item), !out.contains(domain) else { continue }
            out.append(domain)
            if out.count >= 50 { break }
        }
        return out
    }

    private static func normaliseBundleIDs(_ raw: [String]) -> [String] {
        var out: [String] = []
        for item in raw {
            let id = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.count <= 128, !out.contains(id) else { continue }
            out.append(id)
            if out.count >= 100 { break }
        }
        return out
    }

    private static func normaliseAllowedSites(_ raw: [AllowedSite]) -> [AllowedSite] {
        var out: [AllowedSite] = []
        for item in raw {
            guard let domain = normaliseDomain(item.domain), !out.contains(where: { $0.domain == domain }) else { continue }
            out.append(AllowedSite(domain: domain, until: item.until))
            if out.count >= 50 { break }
        }
        return out
    }

    /// Applies the settings a parent changed on the parent phone. The parent's
    /// decision replaces the child's PIN gate: the PIN protects the phone from
    /// the child, not from the parent.
    func applyFamilySettings(_ settings: FamilySettings) async {
        var changed = false
        isApplyingParentSettings = true
        defer { isApplyingParentSettings = false }

        // Turning the adult filter on needs Screen Time access. If access is
        // off, leave it for a later sync instead of raising an alert each time.
        if settings.adultFilter != adultFilterOn, settings.adultFilter ? isAuthorized : true {
            await setAdultFilter(settings.adultFilter)
            changed = true
        }
        if settings.gamblingFilter != gamblingFilterOn {
            await setGamblingFilter(settings.gamblingFilter)
            changed = true
        }
        if settings.skinMask != skinFilterOn {
            setSkinFilter(settings.skinMask)
            changed = true
        }
        // Filter VPN is the layer that filters every app on this phone.
        if settings.filterVpn != filterVpnOn {
            await setFilterVPN(settings.filterVpn)
            changed = true
        }
        // Extra blocked keywords. Safe search is an Android-only switch; iOS
        // enforces safe search inside its own filter.
        let keywords = settings.keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && !NetlockShared.defaultKeywords.contains($0) }
        if keywords != userKeywords {
            NetlockShared.userKeywords = keywords
            userKeywords = NetlockShared.userKeywords
            keywordsChanged()
            changed = true
        }
        // Screen Time app limits chosen by the parent.
        let limits = settings.appLimits.filter { !$0.id.isEmpty && $0.minutes > 0 }
        if limits != parentAppLimits, isAuthorized {
            parentAppLimits = limits
            if let data = try? JSONEncoder().encode(limits) {
                defaults.set(data, forKey: Key.parentAppLimits)
            }
            await AppDetector.refreshTokenCache()
            // Keep each rule's id, so a limit already reached today stays
            // reached when the parent changes a different limit.
            let savedIDs = defaults.dictionary(forKey: Key.parentAppLimitRuleIDs) as? [String: String] ?? [:]
            var ruleIDs: [String: String] = [:]
            var rules: [LimitRule] = []
            for limit in limits {
                let selection = parentSelection(ids: [limit.id])
                guard !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty else { continue }
                let id = savedIDs[limit.id].flatMap(UUID.init(uuidString:)) ?? UUID()
                ruleIDs[limit.id] = id.uuidString
                rules.append(LimitRule(id: id, minutes: limit.minutes, selection: selection))
            }
            defaults.set(ruleIDs, forKey: Key.parentAppLimitRuleIDs)
            limitRules = rules
            saveLimits()
            changed = true
        }
        // App schedule window chosen by the parent.
        let scheduleStart = min(max(settings.scheduleStart, 0), 1439)
        let scheduleEnd = min(max(settings.scheduleEnd, 0), 1439)
        let scheduleApps = settings.scheduleApps.filter { !$0.isEmpty }
        let parentExtras = Array(settings.extraSchedules.prefix(5))
        if settings.scheduleOn != limitScheduleOn
            || scheduleStart != limitScheduleStart
            || scheduleEnd != limitScheduleEnd
            || scheduleApps != parentScheduleApps
            || parentExtras != extraSchedules {
            limitScheduleOn = settings.scheduleOn
            limitScheduleStart = scheduleStart
            limitScheduleEnd = scheduleEnd
            if scheduleApps != parentScheduleApps {
                parentScheduleApps = scheduleApps
                defaults.set(scheduleApps, forKey: Key.parentScheduleApps)
                await AppDetector.refreshTokenCache()
                limitScheduleSelection = parentSelection(ids: scheduleApps)
            }
            if parentExtras != extraSchedules {
                extraSchedules = parentExtras
                NetlockShared.setExtraSchedules(parentExtras.map(\.shared))
            }
            saveLimits()
            changed = true
        }
        let sites = Self.normaliseDomains(settings.sites)
        if sites != blockedDomains {
            blockedDomains = sites
            defaults.set(blockedDomains, forKey: Key.blockedDomains)
            if adultFilterOn {
                shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
            }
            syncTunnelDomains()
            changed = true
        }
        // Parent-chosen apps need Screen Time access to make their tokens.
        // When access is off the list is left for a later sync.
        let blockedApps = Self.normaliseBundleIDs(settings.blockedApps)
        let dismissed = Set(dismissedParentBlockedApps)
        let dismissedByChild = !blockedApps.isEmpty && Set(blockedApps) == dismissed
        if !dismissedByChild, !dismissed.isEmpty {
            // The parent changed the list, so the child unlock no longer applies.
            dismissedParentBlockedApps = []
            defaults.removeObject(forKey: Key.dismissedParentBlockedApps)
        }
        if dismissedByChild {
            // Kept off on purpose after a parent PIN unlock.
        } else {
            if isAuthorized, !blockedApps.isEmpty || blockedApps != parentBlockedApps {
                await AppDetector.refreshTokenCache()
            }
            if blockedApps != parentBlockedApps, isAuthorized {
                parentBlockedApps = blockedApps
                defaults.set(blockedApps, forKey: Key.parentBlockedApps)
                shields.applyApps(appSelection, bundleIDs: Set(parentBlockedApps))
                appsShielded = shields.areAppsShielded
                changed = true
            } else if isAuthorized, !parentBlockedApps.isEmpty, !shields.areAppsShielded {
                // The parent list was saved before the app token was known. Apply
                // it again now that the token cache is filled.
                shields.applyApps(appSelection, bundleIDs: Set(parentBlockedApps))
                appsShielded = shields.areAppsShielded
                changed = true
            }
        }
        let allowed = Self.normaliseAllowedSites(settings.allow)
        if allowed != allowedSites {
            allowedSites = allowed
            NetlockShared.setAllowedSites(allowed.map {
                NetlockShared.AllowedSiteData(domain: $0.domain, until: $0.until)
            })
            if adultFilterOn {
                shields.applyAdultFilter(blocked: blockedDomains, allowed: activeAllowedDomains)
            }
            if dnsInstalled {
                let entries = tunnelAllowedSites
                Task { try? await tunnel.updateAllowedSites(entries) }
            }
            changed = true
        }
        let quietStart = min(max(settings.quietStart, 0), 1439)
        let quietEnd = min(max(settings.quietEnd, 0), 1439)
        if settings.quietOn != bedtimeOn || quietStart != bedtimeStart || quietEnd != bedtimeEnd {
            bedtimeOn = settings.quietOn
            bedtimeStart = quietStart
            bedtimeEnd = quietEnd
            NetlockShared.setBedtimeOn(bedtimeOn)
            NetlockShared.setBedtimeWindow(start: bedtimeStart, end: bedtimeEnd)
            ScreenTimeLimits.apply()
            changed = true
        }
        if settings.paused != restrictionsPaused {
            if settings.paused {
                pauseRestrictions(for: nil)
            } else {
                resumeRestrictions()
            }
            changed = true
        }
        if settings.dailyLimit != dailyLimitMinutes {
            setDailyLimit(minutes: settings.dailyLimit > 0 ? settings.dailyLimit : nil)
            changed = true
        }
        if settings.keepEssentials != keepEssentialsOn {
            setKeepEssentials(settings.keepEssentials)
            changed = true
        }
        if settings.allowOtherVPN != allowOtherVPN {
            setAllowOtherVPN(settings.allowOtherVPN)
            changed = true
        }
        // The two deletion/install locks need Screen Time access. Leave them
        // for a later sync when access is off.
        if isAuthorized {
            if settings.denyRemoval != appRemovalBlocked {
                await setAppRemovalBlocked(settings.denyRemoval)
                changed = true
            }
            if settings.denyInstalls != appInstallsBlocked {
                await setAppInstallsBlocked(settings.denyInstalls)
                changed = true
            }
        }
        if settings.parentOnly != parentOnlySettings {
            parentOnlySettings = settings.parentOnly
            defaults.set(parentOnlySettings, forKey: Key.parentOnlySettings)
            changed = true
        }
        if changed {
            NetlockShared.log("parent", "Settings changed by a parent.")
            sharedEvents = NetlockShared.events()
        }
    }

    /// A Screen Time selection made from a list of app bundle ids.
    private func parentSelection(ids: [String]) -> FamilyActivitySelection {
        var selection = FamilyActivitySelection()
        for id in ids {
            if let token = AppDetector.token(forBundleID: id) {
                selection.applicationTokens.insert(token)
            }
        }
        return selection
    }

    /// Called when the parent phone unlinks. The settings lock came from that
    /// phone, so the phone must not stay locked behind a parent that is gone.
    func releaseParentOnlyLock() {
        guard parentOnlySettings else { return }
        parentOnlySettings = false
        defaults.set(false, forKey: Key.parentOnlySettings)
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
        family.report(kind: "tamper", detail: detail)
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
