import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// Registers the Screen Time restrictions with `DeviceActivityCenter`: daily app
/// limits, the app schedule, bedtime mode, the whole-device daily limit and the
/// one-off pause window. The monitor in the NetlockActivity extension puts the
/// shields on when a limit is reached or a window opens.
@MainActor
enum ScreenTimeLimits {
    static let limitsActivity = DeviceActivityName("netlock.limits")
    static let scheduleActivity = DeviceActivityName("netlock.schedule")
    static let scheduleActivityAM = DeviceActivityName("netlock.schedule.am")
    static let bedtimeActivity = DeviceActivityName("netlock.bedtime")
    static let bedtimeActivityAM = DeviceActivityName("netlock.bedtime.am")
    static let dailyActivity = DeviceActivityName("netlock.daily")
    static let pauseActivity = DeviceActivityName("netlock.pause")

    static let eventPrefix = "netlock.limit."
    static let dailyEvent = DeviceActivityEvent.Name("netlock.daily.reached")

    /// A pause further away than this means "until the parent resumes".
    static let untilResumedSeconds: TimeInterval = 365 * 86_400

    static let limitsStore = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Limits"))
    static let scheduleStore = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Schedule"))
    static let bedtimeStore = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Bedtime"))
    static let dailyStore = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Daily"))

    static func encode(_ selection: FamilyActivitySelection) -> Data? {
        try? PropertyListEncoder().encode(selection)
    }

    static func decode(_ data: Data?) -> FamilyActivitySelection {
        guard let data,
              let selection = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data)
        else { return FamilyActivitySelection() }
        return selection
    }

    /// Signature of what `apply()` registers, held for this process.
    @MainActor private static var lastSignature: String?

    /// Everything `apply()` registers as one string. A limit change changes it.
    private static func signature() -> String {
        // Bump the version when the event setup changes, so old installs
        // restart their monitors once and pick up the new setup.
        var parts: [String] = ["v|2"]
        for rule in NetlockShared.limitRules.sorted(by: { $0.id < $1.id }) {
            parts.append("l|\(rule.id)|\(rule.minutes)|\(rule.selection.base64EncodedString())")
        }
        parts.append("s|\(NetlockShared.scheduleOn)|\(NetlockShared.scheduleStart)|\(NetlockShared.scheduleEnd)|\(NetlockShared.scheduleSelection?.base64EncodedString() ?? "")")
        let extras = NetlockShared.extraSchedules
            .map { "\($0.id)|\($0.on ? 1 : 0)|\($0.start)|\($0.end)" }
            .joined(separator: ",")
        parts.append("x|\(extras)")
        parts.append("b|\(NetlockShared.bedtimeOn)|\(NetlockShared.bedtimeStart)|\(NetlockShared.bedtimeEnd)")
        parts.append("d|\(NetlockShared.dailyLimitMinutes)")
        parts.append("p|\(NetlockShared.pauseUntil?.timeIntervalSince1970 ?? 0)")
        return parts.joined(separator: "\n")
    }

    /// Re-registers every monitor from the stored settings and puts the Shields
    /// that should be on right now back in place. Restarts the monitors only
    /// when their setup changed: stopping and starting them again would reset
    /// the daily limit counters, and `refresh()` calls this each time.
    static func apply() {
        let current = signature()
        if current == lastSignature {
            reapplyShields()
            return
        }
        lastSignature = current
        let center = DeviceActivityCenter()
        let names: [DeviceActivityName] = [
            limitsActivity, scheduleActivity, scheduleActivityAM,
            bedtimeActivity, bedtimeActivityAM, dailyActivity, pauseActivity,
        ]
        for name in names where center.activities.contains(name) {
            center.stopMonitoring([name])
        }
        for name in center.activities where name.rawValue.hasPrefix("netlock.schedule.extra.") {
            center.stopMonitoring([name])
        }

        registerLimits(center)
        registerSchedule(center)
        registerBedtime(center)
        registerDaily(center)
        registerPause(center)
        reapplyShields()
    }

    private static func registerLimits(_ center: DeviceActivityCenter) {
        let rules = NetlockShared.limitRules
        guard !rules.isEmpty else { return }
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        var hasTokens = false
        for rule in rules {
            let selection = decode(rule.selection)
            let apps = selection.applicationTokens
            let categories = selection.categoryTokens
            let sites = selection.webDomainTokens
            guard !apps.isEmpty || !categories.isEmpty || !sites.isEmpty else { continue }
            hasTokens = true
            let minutes = min(max(rule.minutes, 1), 24 * 60)
            events[DeviceActivityEvent.Name(eventPrefix + rule.id)] = DeviceActivityEvent(
                applications: apps,
                categories: categories,
                webDomains: sites,
                threshold: DateComponents(minute: minutes),
                includesPastActivity: true
            )
        }
        guard hasTokens else { return }
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: true
        )
        try? center.startMonitoring(limitsActivity, during: schedule, events: events)
    }

    private static func registerSchedule(_ center: DeviceActivityCenter) {
        let selection = decode(NetlockShared.scheduleSelection)
        let scheduledApps = selection.applicationTokens
        let scheduledCategories = selection.categoryTokens
        guard !scheduledApps.isEmpty || !scheduledCategories.isEmpty else { return }

        if NetlockShared.scheduleOn {
            let start = NetlockShared.scheduleStart
            let end = NetlockShared.scheduleEnd
            if start != end {
                if start < end {
                    try? center.startMonitoring(scheduleActivity, during: window(from: start, to: end))
                } else {
                    // A window past midnight is two intervals: start to 23:59, and
                    // 00:00 to end.
                    try? center.startMonitoring(
                        scheduleActivity,
                        during: window(from: start, to: 23 * 60 + 59)
                    )
                    try? center.startMonitoring(
                        scheduleActivityAM,
                        during: window(from: 0, to: end)
                    )
                }
            }
        }

        // Extra schedules use the same app selection as the main schedule.
        for entry in NetlockShared.extraSchedules where entry.on && entry.start != entry.end {
            let base = "netlock.schedule.extra.\(entry.id)"
            if entry.start < entry.end {
                try? center.startMonitoring(
                    DeviceActivityName(base),
                    during: window(from: entry.start, to: entry.end)
                )
            } else {
                try? center.startMonitoring(
                    DeviceActivityName(base + ".pm"),
                    during: window(from: entry.start, to: 23 * 60 + 59)
                )
                try? center.startMonitoring(
                    DeviceActivityName(base + ".am"),
                    during: window(from: 0, to: entry.end)
                )
            }
        }
    }

    private static func registerBedtime(_ center: DeviceActivityCenter) {
        guard NetlockShared.bedtimeOn else { return }
        let start = NetlockShared.bedtimeStart
        let end = NetlockShared.bedtimeEnd
        guard start != end else { return }
        if start < end {
            try? center.startMonitoring(bedtimeActivity, during: window(from: start, to: end))
        } else {
            try? center.startMonitoring(
                bedtimeActivity,
                during: window(from: start, to: 23 * 60 + 59)
            )
            try? center.startMonitoring(
                bedtimeActivityAM,
                during: window(from: 0, to: end)
            )
        }
    }

    private static func registerDaily(_ center: DeviceActivityCenter) {
        let limit = NetlockShared.dailyLimitMinutes
        guard limit > 0 else { return }
        let event = DeviceActivityEvent(
            applications: [],
            categories: [],
            webDomains: [],
            threshold: DateComponents(minute: min(max(limit, 1), 23 * 60 + 59)),
            includesPastActivity: true
        )
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: true
        )
        try? center.startMonitoring(
            dailyActivity,
            during: schedule,
            events: [dailyEvent: event]
        )
    }

    /// Registers the one-off interval that ends a timed pause. A pause "until
    /// resumed" has no end and needs no interval. iOS rejects windows shorter
    /// than 15 minutes, so a short pause starts a little in the past and keeps
    /// its real end.
    private static func registerPause(_ center: DeviceActivityCenter) {
        guard let until = NetlockShared.pauseUntil,
              NetlockShared.isPauseActive,
              until.timeIntervalSinceNow < untilResumedSeconds
        else { return }

        let calendar = Calendar.current
        let now = Date()
        let endSeconds = max(until.timeIntervalSince1970, now.timeIntervalSince1970 + 60)
        let end = Date(timeIntervalSince1970: ceil(endSeconds / 60) * 60)
        var start = now
        if end.timeIntervalSince(now) < 15 * 60 {
            start = end.addingTimeInterval(-15 * 60)
        }
        if calendar.component(.hour, from: start) == calendar.component(.hour, from: end),
           calendar.component(.minute, from: start) == calendar.component(.minute, from: end) {
            start = start.addingTimeInterval(60)
        }
        let components: Set<Calendar.Component> = [
            .year, .month, .day, .hour, .minute, .second,
        ]
        let schedule = DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(components, from: start),
            intervalEnd: calendar.dateComponents(components, from: end),
            repeats: false
        )
        try? center.startMonitoring(pauseActivity, during: schedule)
    }

    private static func window(from start: Int, to end: Int) -> DeviceActivitySchedule {
        DeviceActivitySchedule(
            intervalStart: DateComponents(hour: start / 60, minute: start % 60),
            intervalEnd: DateComponents(hour: end / 60, minute: end % 60),
            repeats: true
        )
    }

    // MARK: - Shields

    static func clearAllShields() {
        for store in [limitsStore, scheduleStore, bedtimeStore, dailyStore] {
            store.shield.applications = nil
            store.shield.applicationCategories = nil
            store.shield.webDomains = nil
        }
    }

    /// Puts the restriction shields on for what should be blocked at this
    /// moment. Called from the app, so the screen updates without waiting for
    /// the monitor extension.
    static func reapplyShields() {
        clearAllShields()
        guard !NetlockShared.isPauseActive else { return }
        let minute = currentMinute()

        let reached = NetlockShared.limitReachedIDs
        if !reached.isEmpty {
            var apps: Set<ApplicationToken> = []
            var categories: Set<ActivityCategoryToken> = []
            var sites: Set<WebDomainToken> = []
            for rule in NetlockShared.limitRules where reached.contains(rule.id) {
                let selection = decode(rule.selection)
                apps.formUnion(selection.applicationTokens)
                categories.formUnion(selection.categoryTokens)
                sites.formUnion(selection.webDomainTokens)
            }
            if !apps.isEmpty { limitsStore.shield.applications = apps }
            if !categories.isEmpty {
                limitsStore.shield.applicationCategories = .specific(categories)
            }
            if !sites.isEmpty { limitsStore.shield.webDomains = sites }
        }

        if NetlockShared.isScheduleActive(at: minute) {
            apply(selection: decode(NetlockShared.scheduleSelection), to: scheduleStore)
        }

        if NetlockShared.bedtimeOn,
           inWindow(start: NetlockShared.bedtimeStart, end: NetlockShared.bedtimeEnd, minute: minute) {
            applyAllExceptEssentials(to: bedtimeStore)
        }

        if NetlockShared.dailyLimitMinutes > 0, NetlockShared.isDailyReachedToday {
            applyAllExceptEssentials(to: dailyStore)
        }
    }

    private static func apply(
        selection: FamilyActivitySelection,
        to store: ManagedSettingsStore
    ) {
        let apps = selection.applicationTokens
        let categories = selection.categoryTokens
        let sites = selection.webDomainTokens
        store.shield.applications = apps.isEmpty ? nil : apps
        store.shield.applicationCategories = categories.isEmpty ? nil : .specific(categories)
        store.shield.webDomains = sites.isEmpty ? nil : sites
    }

    /// Shields every app except Netlock and the essentials, the same set the
    /// dead-man switch keeps usable.
    private static func applyAllExceptEssentials(to store: ManagedSettingsStore) {
        var exempt: Set<ApplicationToken> = []
        for bundleID in NetlockShared.essentialBundleIDs where NetlockShared.essentialsOn {
            if let token = Application(bundleIdentifier: bundleID).token {
                exempt.insert(token)
            }
        }
        if let token = Application(bundleIdentifier: NetlockShared.appBundleID).token {
            exempt.insert(token)
        }
        store.shield.applications = nil
        store.shield.applicationCategories = .all(except: exempt)
    }

    private static func inWindow(start: Int, end: Int, minute: Int) -> Bool {
        guard start != end else { return false }
        if start < end {
            return minute >= start && minute < end
        }
        return minute >= start || minute < end
    }

    private static func currentMinute() -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
