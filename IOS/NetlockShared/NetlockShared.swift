import Foundation

/// The one place the app and its two extensions can all read and write.
///
/// Without this, a takeover that happens while Netlock is suspended is invisible
/// until the app next launches, and the DeviceActivity extension cannot tell
/// what the app decided. Everything here is device-local: an App Group container,
/// nothing sent anywhere.
enum NetlockShared {
    /// Must match the App Group enabled on the app, VPN, Screen Time monitor and
    /// Safari blocker App IDs.
    static let appGroupID = "group.com.joshc.Netlock"

    /// The app's bundle identifier, so an extension can keep Netlock itself
    /// open while it shields every other app.
    static let appBundleID = "com.joshc.Netlock"

    static let defaults: UserDefaults = UserDefaults(suiteName: appGroupID) ?? .standard

    enum Key {
        static let events = "netlock.events"
        static let lockdownArmedAt = "netlock.lockdownArmedAt"
        static let lockdownReason = "netlock.lockdownReason"
        static let essentialsOn = "netlock.essentialsOn"
        static let paused = "netlock.paused"
        static let keywords = "netlock.keywords"
        static let allowedSites = "netlock.allowedSites"
        static let skinFilterOn = "netlock.skinFilterOn"
        static let gamblingFilterOn = "netlock.gamblingFilterOn"
        static let otherVPNUntil = "netlock.otherVPNUntil"
        static let allowOtherVPN = "netlock.allowOtherVPN"
        static let dailyStats = "netlock.dailyStats"
        static let limitRules = "netlock.limitRules"
        static let scheduleOn = "netlock.scheduleOn"
        static let scheduleStart = "netlock.scheduleStart"
        static let scheduleEnd = "netlock.scheduleEnd"
        static let scheduleSelection = "netlock.scheduleSelection"
        static let extraSchedules = "netlock.extraSchedules"
        static let dailyGoalMinutes = "netlock.dailyGoalMinutes"
        static let focusUntil = "netlock.focusUntil"
        static let bedtimeOn = "netlock.bedtimeOn"
        static let bedtimeStart = "netlock.bedtimeStart"
        static let bedtimeEnd = "netlock.bedtimeEnd"
        static let dailyLimitMinutes = "netlock.dailyLimitMinutes"
        static let pauseUntil = "netlock.pauseUntil"
        static let limitReached = "netlock.limitReached"
        static let limitReachedDay = "netlock.limitReachedDay"
        static let dailyReachedDay = "netlock.dailyReachedDay"
        static let widgetStatus = "netlock.widgetStatus"
        static let widgetBlockedToday = "netlock.widgetBlockedToday"
        static let widgetUpdatedAt = "netlock.widgetUpdatedAt"
        static let widgetDailyLimit = "netlock.widgetDailyLimit"
        static let widgetLimitReached = "netlock.widgetLimitReached"
        static let widgetPausedUntil = "netlock.widgetPausedUntil"
        static let weekLog = "netlock.weekLog"
        static let focusStartAt = "netlock.focusStartAt"
        static let focusEndAt = "netlock.focusEndAt"
    }

    // MARK: - App limits and schedule

    /// One daily limit: the encoded `FamilyActivitySelection` to shield and the
    /// minutes allowed each day. Stored as plain values so the device activity
    /// monitor in the extension can read the same list without a decoder model.
    struct LimitRuleData {
        let id: String
        let minutes: Int
        let selection: Data
    }

    static var limitRules: [LimitRuleData] {
        let raw = defaults.array(forKey: Key.limitRules) as? [[String: Any]] ?? []
        return raw.compactMap { entry in
            guard let id = entry["id"] as? String,
                  let minutes = entry["minutes"] as? Int,
                  let selection = entry["selection"] as? Data
            else { return nil }
            return LimitRuleData(id: id, minutes: minutes, selection: selection)
        }
    }

    static func setLimitRules(_ rules: [LimitRuleData]) {
        let raw: [[String: Any]] = rules.map {
            ["id": $0.id, "minutes": $0.minutes, "selection": $0.selection]
        }
        defaults.set(raw, forKey: Key.limitRules)
    }

    static var scheduleOn: Bool {
        defaults.bool(forKey: Key.scheduleOn)
    }

    static func setScheduleOn(_ on: Bool) {
        defaults.set(on, forKey: Key.scheduleOn)
    }

    /// Minutes from midnight, 0 to 1439. Default 21:00 to 07:00.
    static var scheduleStart: Int {
        defaults.object(forKey: Key.scheduleStart) as? Int ?? 21 * 60
    }

    static var scheduleEnd: Int {
        defaults.object(forKey: Key.scheduleEnd) as? Int ?? 7 * 60
    }

    static func setScheduleWindow(start: Int, end: Int) {
        defaults.set(min(max(start, 0), 1439), forKey: Key.scheduleStart)
        defaults.set(min(max(end, 0), 1439), forKey: Key.scheduleEnd)
    }

    static var scheduleSelection: Data? {
        defaults.data(forKey: Key.scheduleSelection)
    }

    static func setScheduleSelection(_ data: Data?) {
        defaults.set(data, forKey: Key.scheduleSelection)
    }

    /// Extra parent schedule windows. They use the same app selection as the
    /// main schedule and add more blocked times, for example a weekend window.
    struct ExtraScheduleData: Codable, Equatable, Identifiable {
        let id: String
        var label: String
        var on: Bool
        var start: Int
        var end: Int
    }

    static var extraSchedules: [ExtraScheduleData] {
        guard let data = defaults.data(forKey: Key.extraSchedules),
              let list = try? JSONDecoder().decode([ExtraScheduleData].self, from: data)
        else { return [] }
        return Array(list.prefix(5))
    }

    static func setExtraSchedules(_ list: [ExtraScheduleData]) {
        let clean = Array(list.prefix(5))
        if let data = try? JSONEncoder().encode(clean) {
            defaults.set(data, forKey: Key.extraSchedules)
        }
    }

    /// True when one extra schedule window is open at this minute.
    static func extraScheduleActive(at minute: Int) -> Bool {
        extraSchedules.contains { entry in
            entry.on && windowContains(start: entry.start, end: entry.end, minute: minute)
        }
    }

    /// True when the main schedule or any enabled extra schedule is open.
    static func isScheduleActive(at minute: Int) -> Bool {
        let main = scheduleOn && windowContains(start: scheduleStart, end: scheduleEnd, minute: minute)
        return main || extraScheduleActive(at: minute)
    }

    static func windowContains(start: Int, end: Int, minute: Int) -> Bool {
        guard start != end else { return false }
        if start < end { return minute >= start && minute < end }
        return minute >= start || minute < end
    }

    // MARK: - Daily goal and focus

    /// Child-chosen daily screen time goal in minutes. 0 means no goal.
    static var dailyGoalMinutes: Int {
        let value = defaults.integer(forKey: Key.dailyGoalMinutes)
        return value == 0 ? 60 : min(max(value, 15), 480)
    }

    static func setDailyGoalMinutes(_ minutes: Int) {
        defaults.set(min(max(minutes, 15), 480), forKey: Key.dailyGoalMinutes)
    }

    static var focusUntil: Date? {
        defaults.object(forKey: Key.focusUntil) as? Date
    }

    static func setFocus(until: Date?) {
        if let until {
            defaults.set(until, forKey: Key.focusUntil)
        } else {
            defaults.removeObject(forKey: Key.focusUntil)
        }
    }

    // MARK: - Bedtime, daily limit and pause

    static var bedtimeOn: Bool {
        defaults.bool(forKey: Key.bedtimeOn)
    }

    static func setBedtimeOn(_ on: Bool) {
        defaults.set(on, forKey: Key.bedtimeOn)
    }

    /// Minutes from midnight, 0 to 1439. Default 21:00 to 07:00.
    static var bedtimeStart: Int {
        defaults.object(forKey: Key.bedtimeStart) as? Int ?? 21 * 60
    }

    static var bedtimeEnd: Int {
        defaults.object(forKey: Key.bedtimeEnd) as? Int ?? 7 * 60
    }

    static func setBedtimeWindow(start: Int, end: Int) {
        defaults.set(min(max(start, 0), 1439), forKey: Key.bedtimeStart)
        defaults.set(min(max(end, 0), 1439), forKey: Key.bedtimeEnd)
    }

    /// Minutes a day for the whole device, or 0 when off.
    static var dailyLimitMinutes: Int {
        defaults.integer(forKey: Key.dailyLimitMinutes)
    }

    static func setDailyLimitMinutes(_ minutes: Int) {
        defaults.set(min(max(minutes, 0), 24 * 60), forKey: Key.dailyLimitMinutes)
    }

    /// While this time is in the future, the Screen Time restrictions are
    /// paused. A date far in the future means "until the parent resumes".
    static var pauseUntil: Date? {
        defaults.object(forKey: Key.pauseUntil) as? Date
    }

    static var isPauseActive: Bool {
        guard let until = pauseUntil else { return false }
        return until > Date()
    }

    static func setPause(until: Date?) {
        if let until {
            defaults.set(until, forKey: Key.pauseUntil)
        } else {
            defaults.removeObject(forKey: Key.pauseUntil)
        }
    }

    /// Day key used by the extensions, matching the daily stats.
    static func dayKey(for date: Date = .now) -> String {
        dayFormatter.string(from: date)
    }

    /// Rules whose daily limit was reached today. Kept so a pause can put the
    /// shields back without waiting for the threshold to fire again.
    static var limitReachedIDs: Set<String> {
        guard defaults.string(forKey: Key.limitReachedDay) == dayKey() else { return [] }
        return Set(defaults.stringArray(forKey: Key.limitReached) ?? [])
    }

    static func markLimitReached(_ id: String) {
        var ids = limitReachedIDs
        ids.insert(id)
        defaults.set(Array(ids), forKey: Key.limitReached)
        defaults.set(dayKey(), forKey: Key.limitReachedDay)
    }

    static func clearLimitReached() {
        defaults.removeObject(forKey: Key.limitReached)
        defaults.set(dayKey(), forKey: Key.limitReachedDay)
    }

    static var isDailyReachedToday: Bool {
        defaults.string(forKey: Key.dailyReachedDay) == dayKey()
    }

    static func markDailyReached() {
        defaults.set(dayKey(), forKey: Key.dailyReachedDay)
        recordDailyLimitReached()
    }

    static func clearDailyReached() {
        defaults.removeObject(forKey: Key.dailyReachedDay)
    }

    // MARK: - Daily traffic stats

    struct DailyStat: Identifiable {
        let day: String
        let queries: Int
        let blocked: Int

        var id: String { day }

        /// The day shown under a bar in the report: "Mon", "Tue", ...
        var label: String {
            let inFormat = DateFormatter()
            inFormat.locale = Locale(identifier: "en_US_POSIX")
            inFormat.dateFormat = "yyyy-MM-dd"
            guard let date = inFormat.date(from: day) else { return day }
            let outFormat = DateFormatter()
            outFormat.dateFormat = "EEE"
            return outFormat.string(from: date)
        }
    }

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Reads the stored blob as plain values, so a cast difference between
    /// UserDefaults and Swift dictionaries cannot drop the counts.
    private static func storedTraffic() -> [String: [String: Int]] {
        let raw = defaults.dictionary(forKey: Key.dailyStats) ?? [:]
        var all: [String: [String: Int]] = [:]
        for (key, value) in raw {
            guard let entry = value as? [String: Any] else { continue }
            all[key] = [
                "q": (entry["q"] as? Int) ?? (entry["q"] as? NSNumber)?.intValue ?? 0,
                "b": (entry["b"] as? Int) ?? (entry["b"] as? NSNumber)?.intValue ?? 0,
            ]
        }
        return all
    }

    /// Adds lookups the filter answered. Called by the VPN extension; keeps the
    /// last ten days and drops older days.
    static func addTraffic(queries: Int, blocked: Int, on date: Date = .now) {
        guard queries > 0 || blocked > 0 else { return }
        let key = dayFormatter.string(from: date)
        var all = storedTraffic()
        var entry = all[key] ?? [:]
        entry["q"] = (entry["q"] ?? 0) + queries
        entry["b"] = (entry["b"] ?? 0) + blocked
        all[key] = entry

        let cutoff = dayFormatter.string(from: Date().addingTimeInterval(-10 * 86_400))
        all = all.filter { $0.key >= cutoff }
        defaults.set(all, forKey: Key.dailyStats)
    }

    /// The last `days` days, oldest first, with zero days filled in.
    static func weeklyStats(days: Int = 7, now: Date = .now) -> [DailyStat] {
        let all = storedTraffic()
        var result: [DailyStat] = []
        let calendar = Calendar(identifier: .gregorian)
        for offset in stride(from: days - 1, through: 0, by: -1) {
            let date = calendar.date(byAdding: .day, value: -offset, to: now) ?? now
            let key = dayFormatter.string(from: date)
            let entry = all[key] ?? [:]
            result.append(
                DailyStat(day: key, queries: entry["q"] ?? 0, blocked: entry["b"] ?? 0)
            )
        }
        return result
    }

    static var blockedToday: Int {
        weeklyStats().last?.blocked ?? 0
    }

    // MARK: - Home screen widget

    /// What the widget shows. The app writes it on every refresh; the widget
    /// reads it from the App Group.
    static var widgetStatus: String {
        defaults.string(forKey: Key.widgetStatus) ?? "Not set up"
    }

    static var widgetBlockedToday: Int {
        defaults.integer(forKey: Key.widgetBlockedToday)
    }

    static var widgetUpdatedAt: Date? {
        defaults.object(forKey: Key.widgetUpdatedAt) as? Date
    }

    /// The whole-device daily limit the app last wrote for the widget.
    static var widgetDailyLimit: Int {
        defaults.integer(forKey: Key.widgetDailyLimit)
    }

    /// True when today's daily limit was reached.
    static var widgetLimitReached: Bool {
        defaults.bool(forKey: Key.widgetLimitReached)
    }

    /// The end of an active restriction pause, for the widget countdown.
    static var widgetPausedUntil: Date? {
        defaults.object(forKey: Key.widgetPausedUntil) as? Date
    }

    static func setWidgetState(status: String, blockedToday: Int) {
        defaults.set(status, forKey: Key.widgetStatus)
        defaults.set(blockedToday, forKey: Key.widgetBlockedToday)
        defaults.set(dailyLimitMinutes, forKey: Key.widgetDailyLimit)
        defaults.set(isDailyReachedToday, forKey: Key.widgetLimitReached)
        if let until = pauseUntil {
            defaults.set(until, forKey: Key.widgetPausedUntil)
        } else {
            defaults.removeObject(forKey: Key.widgetPausedUntil)
        }
        defaults.set(Date(), forKey: Key.widgetUpdatedAt)
    }

    // MARK: - Weekly report

    /// One day of the child's own week report: the daily limit that was set,
    /// whether it was reached, and the focus sessions the child started.
    /// Kept on this phone only.
    struct DayPlan: Identifiable {
        let day: String
        let limitMinutes: Int
        let limitHit: Bool
        let focusMinutes: Int
        let focusSessions: Int

        var id: String { day }

        /// True when a limit was set that day and the child stayed under it.
        var goalMet: Bool { limitMinutes > 0 && !limitHit }

        /// "Mon", "Tue", ... from the stored day key.
        var label: String {
            guard let date = dayFormatter.date(from: day) else { return day }
            let format = DateFormatter()
            format.dateFormat = "EEE"
            return format.string(from: date)
        }
    }

    private static func storedWeek() -> [String: [String: Int]] {
        let raw = defaults.dictionary(forKey: Key.weekLog) ?? [:]
        var all: [String: [String: Int]] = [:]
        for (key, value) in raw {
            guard let entry = value as? [String: Any] else { continue }
            var clean: [String: Int] = [:]
            for field in ["limit", "hit", "focusMin", "focusSessions"] {
                clean[field] = (entry[field] as? Int) ?? (entry[field] as? NSNumber)?.intValue ?? 0
            }
            all[key] = clean
        }
        return all
    }

    private static func saveWeek(_ all: [String: [String: Int]]) {
        let cutoff = dayFormatter.string(from: Date().addingTimeInterval(-14 * 86_400))
        defaults.set(all.filter { $0.key >= cutoff }, forKey: Key.weekLog)
    }

    /// Remembers the whole-device daily limit that is in force today. Called by
    /// the app and the Screen Time monitor, so a day with no limit reached
    /// still counts as inside the limit.
    static func recordDailyLimit(minutes: Int, on date: Date = .now) {
        guard minutes > 0 else { return }
        let key = dayFormatter.string(from: date)
        var all = storedWeek()
        var entry = all[key] ?? [:]
        entry["limit"] = max(entry["limit"] ?? 0, minutes)
        all[key] = entry
        saveWeek(all)
    }

    /// Marks that today's daily limit was reached.
    static func recordDailyLimitReached(on date: Date = .now) {
        let key = dayFormatter.string(from: date)
        var all = storedWeek()
        var entry = all[key] ?? [:]
        entry["hit"] = 1
        all[key] = entry
        saveWeek(all)
    }

    /// Notes that a focus session started. A session that runs out while the
    /// app is closed is added when the app next opens.
    static func beginFocus(minutes: Int, now: Date = .now) {
        if defaults.object(forKey: Key.focusEndAt) != nil {
            finishFocus(now: now)
        }
        let end = now.addingTimeInterval(TimeInterval(max(minutes, 1) * 60))
        defaults.set(now, forKey: Key.focusStartAt)
        defaults.set(end, forKey: Key.focusEndAt)
    }

    /// Adds the running focus session to the day's report. `now` is the end
    /// time used for a session that was ended early.
    static func finishFocus(now: Date = .now) {
        guard let end = defaults.object(forKey: Key.focusEndAt) as? Date else { return }
        let start = defaults.object(forKey: Key.focusStartAt) as? Date ?? end.addingTimeInterval(-30 * 60)
        defaults.removeObject(forKey: Key.focusStartAt)
        defaults.removeObject(forKey: Key.focusEndAt)
        // A session older than two days is stale; do not add it.
        guard now.timeIntervalSince(end) < 2 * 86_400 else { return }
        let stop = min(now, end)
        let minutes = Int(max(0, stop.timeIntervalSince(start)) / 60)
        guard minutes > 0 else { return }
        let key = dayFormatter.string(from: start)
        var all = storedWeek()
        var entry = all[key] ?? [:]
        entry["focusMin"] = (entry["focusMin"] ?? 0) + minutes
        entry["focusSessions"] = (entry["focusSessions"] ?? 0) + 1
        all[key] = entry
        saveWeek(all)
    }

    /// Ends a focus session that has already run out.
    static func finishFocusIfDue(now: Date = .now) {
        guard let end = defaults.object(forKey: Key.focusEndAt) as? Date, end <= now else { return }
        finishFocus(now: end)
    }

    /// The last `days` days, oldest first, for the child's weekly report.
    static func weekActivity(days: Int = 7, now: Date = .now) -> [DayPlan] {
        let all = storedWeek()
        var result: [DayPlan] = []
        let calendar = Calendar(identifier: .gregorian)
        for offset in stride(from: days - 1, through: 0, by: -1) {
            let date = calendar.date(byAdding: .day, value: -offset, to: now) ?? now
            let key = dayFormatter.string(from: date)
            let entry = all[key] ?? [:]
            result.append(
                DayPlan(
                    day: key,
                    limitMinutes: entry["limit"] ?? 0,
                    limitHit: (entry["hit"] ?? 0) > 0,
                    focusMinutes: entry["focusMin"] ?? 0,
                    focusSessions: entry["focusSessions"] ?? 0
                )
            )
        }
        return result
    }

    // MARK: - Safari skin filter

    /// On by default. The Safari web extension reads this from the App Group
    /// and covers images with a skin-toned area.
    static var skinFilterOn: Bool {
        defaults.object(forKey: Key.skinFilterOn) as? Bool ?? true
    }

    static func setSkinFilterOn(_ on: Bool) {
        defaults.set(on, forKey: Key.skinFilterOn)
    }

    // MARK: - Gambling filter

    /// On by default. The filter VPN and the Safari blocker read this from the
    /// App Group, so a parent change applies without a tunnel restart.
    static var gamblingFilterOn: Bool {
        defaults.object(forKey: Key.gamblingFilterOn) as? Bool ?? true
    }

    static func setGamblingFilterOn(_ on: Bool) {
        defaults.set(on, forKey: Key.gamblingFilterOn)
    }

    // MARK: - Other VPN

    /// Off unless a parent turns it on. When off, Netlock takes the VPN slot
    /// back as soon as it can instead of letting another VPN run for an hour.
    static var allowOtherVPN: Bool {
        defaults.bool(forKey: Key.allowOtherVPN)
    }

    static func setAllowOtherVPN(_ on: Bool) {
        defaults.set(on, forKey: Key.allowOtherVPN)
    }

    /// Another VPN took the one VPN slot. It can run until this time (one hour
    /// after it started); then Netlock reconnects its own tunnel.
    static var otherVPNUntil: Date? {
        defaults.object(forKey: Key.otherVPNUntil) as? Date
    }

    /// Starts the one-hour window if it is not running already.
    @discardableResult
    static func beginOtherVPNWindow() -> Date {
        if let until = otherVPNUntil, until > Date() { return until }
        let until = Date().addingTimeInterval(3600)
        defaults.set(until, forKey: Key.otherVPNUntil)
        return until
    }

    static func clearOtherVPNWindow() {
        defaults.removeObject(forKey: Key.otherVPNUntil)
    }

    // MARK: - Pause

    /// The parent handed the VPN slot to another app on purpose. The extension
    /// reads this in `stopTunnel` so a deliberate stop does not arm the
    /// dead-man switch.
    static var isPaused: Bool {
        defaults.bool(forKey: Key.paused)
    }

    static func setPaused(_ paused: Bool) {
        defaults.set(paused, forKey: Key.paused)
    }

    // MARK: - Essentials

    /// Kept usable while the dead-man switch is on, so an outage never leaves a
    /// child unable to call home. Browsers are deliberately absent.
    static let essentialBundleIDs = [
        "com.apple.mobilephone",   // Phone
        "com.apple.facetime",      // FaceTime
        "com.apple.MobileSMS",     // Messages
    ]

    /// On unless a parent turned it off on the Screen Time tab.
    static var essentialsOn: Bool {
        defaults.object(forKey: Key.essentialsOn) as? Bool ?? true
    }

    static func setEssentialsOn(_ on: Bool) {
        defaults.set(on, forKey: Key.essentialsOn)
    }

    static var exemptBundleIDs: [String] {
        essentialsOn ? essentialBundleIDs : []
    }

    /// Focus mode always keeps Phone, FaceTime and Messages usable, so a child
    /// can still call home during a study session.
    static var focusExemptBundleIDs: [String] {
        essentialBundleIDs
    }

    // MARK: - Event log

    /// Stored as property-list dictionaries rather than Codable so the same file
    /// compiles for the app (MainActor by default) and the extensions (not).
    private static func rawEvents() -> [[String: Any]] {
        defaults.array(forKey: Key.events) as? [[String: Any]] ?? []
    }

    struct Event {
        let date: Date
        let kind: String
        let detail: String
    }

    static func log(_ kind: String, _ detail: String) {
        var stored = rawEvents()
        stored.insert(["date": Date(), "kind": kind, "detail": detail], at: 0)
        if stored.count > 50 {
            stored.removeLast(stored.count - 50)
        }
        defaults.set(stored, forKey: Key.events)
    }

    static func events(limit: Int = 20) -> [Event] {
        rawEvents().prefix(limit).compactMap { entry in
            guard let date = entry["date"] as? Date,
                  let detail = entry["detail"] as? String else { return nil }
            return Event(date: date, kind: entry["kind"] as? String ?? "", detail: detail)
        }
    }

    static func clearEvents() {
        defaults.removeObject(forKey: Key.events)
    }

    // MARK: - Lockdown marker

    /// Written by whichever side arms the lock — the app, or the VPN extension
    /// when iOS stops the tunnel with Netlock suspended — so the app can say
    /// when protection went down and why.
    static func markLockdownArmed(reason: String) {
        defaults.set(Date(), forKey: Key.lockdownArmedAt)
        defaults.set(reason, forKey: Key.lockdownReason)
        log("lockdown", reason)
    }

    static func clearLockdownMark() {
        defaults.removeObject(forKey: Key.lockdownArmedAt)
        defaults.removeObject(forKey: Key.lockdownReason)
    }

    static var lockdownArmedAt: Date? {
        defaults.object(forKey: Key.lockdownArmedAt) as? Date
    }

    static var lockdownReason: String? {
        defaults.string(forKey: Key.lockdownReason)
    }

    // MARK: - Keyword filter

    /// Built-in words. They are always on: the app offers no switch and no way
    /// to remove them. The only choice is to add more words. The list is the
    /// same as the Android app's `Keywords.defaults`.
    static let defaultKeywords: [String] = [
        "bdsm", "blowjob", "bongacams", "brazzers", "camgirl", "camwhores",
        "chaturbate", "childporn", "daftsex", "e621", "eporner", "erotic",
        "fansly", "fapello", "fetish", "handjob", "hentai", "hqporner",
        "jailbait", "livejasmin", "lolicon", "milf", "motherless", "nhentai",
        "nude", "nudes", "nudity", "onlyfans", "playboy", "porn", "porno",
        "pornhub", "redtube", "rule34", "sexcam", "sexchat", "sexting",
        "sextube", "sexy", "shotacon", "spankbang", "stripchat", "threesome",
        "upskirt", "voyeur", "xhamster", "xnxx", "xvideo", "xvideos", "xxx",
        "youporn", "adultfriendfinder", "camsex", "fetlife", "pornvid",
        "sexvid", "sexvideo",
    ]

    static let maxKeywords = 50

    /// One lowercase word of 3 to 30 letters, digits or hyphens, or nil.
    static func normaliseKeyword(_ raw: String) -> String? {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard word.count >= 3, word.count <= 30 else { return nil }
        guard word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            return nil
        }
        guard word.first != "-", word.last != "-" else { return nil }
        return word
    }

    /// Words the parent added. Kept in the App Group so the VPN and Safari
    /// extensions read the same list without being told.
    static var userKeywords: [String] {
        get {
            let stored = defaults.stringArray(forKey: Key.keywords) ?? []
            var list: [String] = []
            for raw in stored {
                guard let word = normaliseKeyword(raw),
                      !defaultKeywords.contains(word),
                      !list.contains(word)
                else { continue }
                list.append(word)
            }
            return Array(list.prefix(maxKeywords))
        }
        set {
            var list: [String] = []
            for raw in newValue {
                guard let word = normaliseKeyword(raw), !list.contains(word) else { continue }
                list.append(word)
            }
            defaults.set(Array(list.prefix(maxKeywords)), forKey: Key.keywords)
        }
    }

    /// Everything the filter uses: built-in words, then the parent's words.
    static var allKeywords: [String] {
        defaultKeywords + userKeywords.filter { !defaultKeywords.contains($0) }
    }

    /// Adds one word. False when the word is not allowed, is already in the
    /// list, or the list is full.
    static func addKeyword(_ raw: String) -> Bool {
        guard let word = normaliseKeyword(raw) else { return false }
        var list = userKeywords
        guard !defaultKeywords.contains(word),
              !list.contains(word),
              list.count < maxKeywords
        else { return false }
        list.append(word)
        userKeywords = list
        return true
    }

    static func removeKeyword(_ word: String) {
        userKeywords = userKeywords.filter { $0 != word }
    }

    /// True when a host name holds any keyword. This is the DNS side: such a
    /// lookup is refused by the tunnel before it leaves the phone.
    static func hostContainsKeyword(_ host: String, keywords: [String]? = nil) -> Bool {
        let name = host.lowercased()
        let words = keywords ?? allKeywords
        for word in words where !word.isEmpty {
            if name.contains(word) { return true }
        }
        return false
    }

    // MARK: - Allowed sites

    /// A site a parent allowed, with an optional end time. `until` nil means
    /// always. Stored as plain values so the tunnel extension reads the same
    /// list without a decoder model.
    struct AllowedSiteData: Equatable {
        let domain: String
        let until: Date?
    }

    static var allowedSites: [AllowedSiteData] {
        let raw = defaults.array(forKey: Key.allowedSites) as? [[String: Any]] ?? []
        return raw.compactMap { entry in
            guard let domain = entry["domain"] as? String, !domain.isEmpty else { return nil }
            return AllowedSiteData(domain: domain, until: entry["until"] as? Date)
        }
    }

    static func setAllowedSites(_ sites: [AllowedSiteData]) {
        let raw: [[String: Any]] = sites.map { site in
            var entry: [String: Any] = ["domain": site.domain]
            if let until = site.until { entry["until"] = until }
            return entry
        }
        defaults.set(raw, forKey: Key.allowedSites)
    }

    // MARK: - Safari keyword rules

    /// Search engines whose result pages are checked for blocked words. Each
    /// entry is a content-blocker domain pattern: `*google.com` covers
    /// google.com and its subdomains.
    static let searchEngineDomains: [String] = [
        "*google.com", "*google.co.uk", "*google.ca", "*google.com.au",
        "*google.co.nz", "*google.ie", "*google.co.za", "*google.co.in",
        "*google.de", "*google.fr", "*google.es", "*google.it",
        "*google.nl", "*google.be", "*google.ch", "*google.at",
        "*google.se", "*google.no", "*google.dk", "*google.fi",
        "*google.pl", "*google.pt", "*google.gr", "*google.cz",
        "*google.com.br", "*google.com.mx", "*google.com.ar", "*google.co.jp",
        "*google.com.sg", "*google.com.hk", "*google.com.tw", "*google.co.kr",
        "*google.com.tr", "*bing.com", "*duckduckgo.com", "*search.yahoo.com",
        "*yandex.com", "*yandex.ru", "*ecosia.org", "*search.brave.com",
        "*startpage.com", "*qwant.com", "*youtube.com", "*mojeek.com",
    ]

    /// Safari content-blocker rules built from the keyword list.
    ///
    /// Two rules per word. One blocks a search result page whose URL holds the
    /// word, on the engines above. The other blocks web images whose link
    /// holds the word, so the Web section is filtered and nothing outside the
    /// browser is touched. A word holds only letters, digits and hyphens, so
    /// it is a valid pattern for Safari's regex subset as it is.
    static func keywordRules(keywords: [String]? = nil) -> [[String: Any]] {
        let words = keywords ?? allKeywords
        var rules: [[String: Any]] = []
        for word in words {
            rules.append([
                "trigger": [
                    "url-filter": word,
                    "if-domain": searchEngineDomains,
                ],
                "action": ["type": "block"],
            ])
            rules.append([
                "trigger": [
                    "url-filter": word,
                    "resource-type": ["image"],
                ],
                "action": ["type": "block"],
            ])
        }
        return rules
    }
}
