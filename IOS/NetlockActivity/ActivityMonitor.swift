import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import WidgetKit

/// Runs inside the Screen Time monitor extension. The app registers daily app
/// limits, the schedule, bedtime mode, the daily device limit and the pause
/// window; when a threshold is reached or a window opens, this puts the shields
/// on, and takes them off when the window closes, a pause starts or a new day
/// begins.
final class ActivityMonitor: DeviceActivityMonitor {
    private let limits = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Limits"))
    private let schedule = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Schedule"))
    private let bedtime = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Bedtime"))
    private let daily = ManagedSettingsStore(named: ManagedSettingsStore.Name("Netlock.Daily"))

    private let eventPrefix = "netlock.limit."
    private let dailyEvent = "netlock.daily.reached"

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        let name = activity.rawValue
        if name == "netlock.limits" {
            // A new day: limits start again from zero.
            NetlockShared.clearLimitReached()
            clearLimits()
        } else if name == "netlock.daily" {
            // A new day: the device budget starts again from zero.
            NetlockShared.clearDailyReached()
            NetlockShared.recordDailyLimit(minutes: NetlockShared.dailyLimitMinutes)
            clearDaily()
            WidgetCenter.shared.reloadAllTimelines()
        } else if name.hasPrefix("netlock.bedtime") {
            if !NetlockShared.isPauseActive { applyBedtime() }
        } else if name.hasPrefix("netlock.schedule") {
            if !NetlockShared.isPauseActive { applySchedule() }
        } else if name == "netlock.pause" {
            if NetlockShared.isPauseActive { clearAll() }
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        let name = activity.rawValue
        if name.hasPrefix("netlock.schedule") {
            // Another schedule window can still be open, so re-check all of them.
            if !NetlockShared.isPauseActive { applySchedule() }
        } else if name.hasPrefix("netlock.bedtime") {
            clearBedtime()
        } else if name == "netlock.pause" {
            // A timed pause is over: put back whatever should still be on.
            // Stopping the activity while a pause is still running also lands
            // here, so only a pause that has really ended is cleared.
            guard let until = NetlockShared.pauseUntil, until <= Date() else { return }
            NetlockShared.setPause(until: nil)
            reapplyRestrictions()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)

        if event.rawValue == dailyEvent {
            NetlockShared.markDailyReached()
            if !NetlockShared.isPauseActive { applyDaily() }
            WidgetCenter.shared.reloadAllTimelines()
            return
        }

        guard event.rawValue.hasPrefix(eventPrefix) else { return }
        let id = String(event.rawValue.dropFirst(eventPrefix.count))
        guard NetlockShared.limitRules.contains(where: { $0.id == id }) else { return }
        // Remember the rule even during a pause, so the shield comes back when
        // the pause ends.
        NetlockShared.markLimitReached(id)
        guard !NetlockShared.isPauseActive else { return }
        applyLimits(NetlockShared.limitReachedIDs)
    }

    // MARK: - Shields

    private func decode(_ data: Data) -> FamilyActivitySelection {
        (try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data))
            ?? FamilyActivitySelection()
    }

    private func applyLimits(_ reached: Set<String>) {
        guard !reached.isEmpty else { return }
        var apps: Set<ApplicationToken> = []
        var categories: Set<ActivityCategoryToken> = []
        var sites: Set<WebDomainToken> = []
        for rule in NetlockShared.limitRules where reached.contains(rule.id) {
            let selection = decode(rule.selection)
            apps.formUnion(selection.applicationTokens)
            categories.formUnion(selection.categoryTokens)
            sites.formUnion(selection.webDomainTokens)
        }
        if !apps.isEmpty { limits.shield.applications = apps }
        if !categories.isEmpty {
            limits.shield.applicationCategories = .specific(categories)
        }
        if !sites.isEmpty { limits.shield.webDomains = sites }
    }

    private func applySchedule() {
        guard NetlockShared.isScheduleActive(at: currentMinute()),
              let data = NetlockShared.scheduleSelection,
              let selection = try? PropertyListDecoder().decode(
                FamilyActivitySelection.self,
                from: data
              )
        else {
            clearSchedule()
            return
        }

        let apps = selection.applicationTokens
        schedule.shield.applications = apps.isEmpty ? nil : apps
        let categories = selection.categoryTokens
        schedule.shield.applicationCategories = categories.isEmpty
            ? nil
            : .specific(categories)
        let sites = selection.webDomainTokens
        schedule.shield.webDomains = sites.isEmpty ? nil : sites
    }

    private func applyBedtime() {
        applyAllExceptEssentials(to: bedtime)
    }

    private func applyDaily() {
        applyAllExceptEssentials(to: daily)
    }

    /// Shields every app except Netlock and the essentials, the same set the
    /// dead-man switch keeps usable.
    private func applyAllExceptEssentials(to store: ManagedSettingsStore) {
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

    private func clearLimits() {
        limits.shield.applications = nil
        limits.shield.applicationCategories = nil
        limits.shield.webDomains = nil
    }

    private func clearSchedule() {
        schedule.shield.applications = nil
        schedule.shield.applicationCategories = nil
        schedule.shield.webDomains = nil
    }

    private func clearBedtime() {
        bedtime.shield.applications = nil
        bedtime.shield.applicationCategories = nil
        bedtime.shield.webDomains = nil
    }

    private func clearDaily() {
        daily.shield.applications = nil
        daily.shield.applicationCategories = nil
        daily.shield.webDomains = nil
    }

    private func clearAll() {
        clearLimits()
        clearSchedule()
        clearBedtime()
        clearDaily()
    }

    /// Puts back what should be on right now: a timed pause has just ended, so
    /// a running schedule or bedtime, an app limit already reached today and a
    /// daily budget already used up all return.
    private func reapplyRestrictions() {
        guard !NetlockShared.isPauseActive else { return }
        clearAll()
        let minute = currentMinute()
        applyLimits(NetlockShared.limitReachedIDs)
        if NetlockShared.isScheduleActive(at: minute) {
            applySchedule()
        }
        if NetlockShared.bedtimeOn,
           inWindow(start: NetlockShared.bedtimeStart, end: NetlockShared.bedtimeEnd, minute: minute) {
            applyBedtime()
        }
        if NetlockShared.dailyLimitMinutes > 0, NetlockShared.isDailyReachedToday {
            applyDaily()
        }
    }

    private func inWindow(start: Int, end: Int, minute: Int) -> Bool {
        guard start != end else { return false }
        if start < end {
            return minute >= start && minute < end
        }
        return minute >= start || minute < end
    }

    private func currentMinute() -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
